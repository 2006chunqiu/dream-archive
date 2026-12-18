import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dream_archive/ai/client.dart';
import 'package:dream_archive/core/events.dart';
import 'package:dream_archive/core/models.dart';
import 'package:dream_archive/data/db.dart';
import 'package:dream_archive/data/dream_repository.dart';
import 'package:dream_archive/data/settings_repository.dart';
import 'package:dream_archive/platform/credentials.dart';
import 'package:dream_archive/platform/storage.dart';
import 'package:dream_archive/services/job_runner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DreamDb db;
  late DreamRepository dreams;
  late SettingsRepository settings;
  late CredentialStore credentials;
  late AppStorage storage;

  setUp(() async {
    db = await DreamDb.openMemory();
    addTearDown(db.close);
    dreams = DreamRepository(db);
    settings = SettingsRepository(db);
    credentials = CredentialStore();
    final directory = await Directory.systemTemp.createTemp('dream-jobs-test-');
    addTearDown(() => directory.delete(recursive: true));
    storage = await AppStorage.at(directory);
    await settings.set('service_provider', 'openai-compatible');
    await settings.set('service_base_url', 'https://text.example.test/v1');
    await credentials.write(CredentialStore.apiKeyKey, 'text-test-key');
  });

  JobRunner runner(MockClient client) {
    final jobs = JobRunner(
      dreams: dreams,
      settings: settings,
      client: AiClient(client: client),
      credentials: credentials,
      storage: storage,
      events: AppEvents(),
    );
    addTearDown(jobs.dispose);
    return jobs;
  }

  for (final (response, code) in [
    (0, 'E04'),
    (402, 'E10'),
    (429, 'E429'),
    (413, 'E413'),
  ]) {
    test('语音失败 $response 保持原录音并返回 $code', () async {
      final f = File(storage.absolute('preserve.m4a'));
      await f.writeAsBytes([7, 4, 1]);
      final id = await dreams.createRecordingDraft(
        audioPath: 'preserve.m4a',
        durationMs: 1500,
      );
      await settings.grant('asr');
      final jobs = runner(
        MockClient((r) async {
          if (response == 0) throw http.ClientException('offline');
          return http.Response('{}', response);
        }),
      );
      final failure = await jobs.advance(id, manual: true);
      expect(failure.message, code);
      expect((await dreams.byId(id))!.audioPath, 'preserve.m4a');
      expect(await f.readAsBytes(), [7, 4, 1]);
    });
  }
  for (final duration in [90001, 1000]) {
    test('免费体验本地拦截超时或超大音频 $duration，不发送请求', () async {
      await settings.set('service_provider', 'experience');
      final f = File(storage.absolute('oversize.m4a'));
      await f.writeAsBytes(Uint8List(duration == 1000 ? 1048577 : 50));
      final id = await dreams.createRecordingDraft(
        audioPath: 'oversize.m4a',
        durationMs: duration,
      );
      await settings.grant('asr');
      var calls = 0;
      final jobs = runner(
        MockClient((r) async {
          calls++;
          return http.Response('{}', 200);
        }),
      );
      final failure = await jobs.advance(id, manual: true);
      expect(calls, 0);
      expect(failure.message, 'E413');
      expect(await f.exists(), true);
    });
  }
  for (final status in [503, 200]) {
    test(
      'empty or failed ASR $status retries audio after returning to review',
      () async {
        final file = File(storage.absolute('clip.m4a'));
        await file.writeAsBytes([1, 2, 3]);
        final id = await dreams.createRecordingDraft(
          audioPath: 'clip.m4a',
          durationMs: 2000,
        );
        await settings.grant('asr');
        var calls = 0;
        final jobs = runner(
          MockClient((req) async {
            expect(req.url.path, endsWith('/audio/transcriptions'));
            calls++;
            if (calls == 1) return http.Response('{"text":""}', status);
            return http.Response('{"text":"shore"}', 200);
          }),
        );
        final failed = await jobs.advance(id, manual: true);
        expect(failed.message, status == 503 ? 'E11' : 'E05');
        await jobs.pauseRetry(id);
        await settings.grant('background');
        await jobs.resumePending();
        expect(calls, 1);
        final d = (await dreams.byId(id))!;
        await dreams.setJobState(d, DreamStatus.review);
        expect(
          (await jobs.advance(id, manual: true, transcribe: true)).ok,
          true,
        );
        expect(calls, 2);
        expect((await dreams.byId(id))!.text, 'shore');
        expect(await settings.consented('text'), false);
        expect(await file.exists(), true);
      },
    );
  }

  test('独立语音端点保留分段，只有同源端点复用文本密钥', () async {
    var requests = 0;
    final client = MockClient((req) async {
      requests++;
      expect(
        req.url,
        Uri.parse('https://speech.example.test/v1/audio/transcriptions'),
      );
      expect(req.headers['Authorization'], 'Bearer speech-test-key');
      expect(req.followRedirects, isFalse);
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'segments': [
              {'text': '梦见山', 'avg_logprob': -12},
              {'text': '下雨', 'confidence': 0.9},
            ],
          }),
        ),
        200,
      );
    });
    await settings.set(
      'service_asr_base_url',
      'https://speech.example.test/v1',
    );
    await settings.set('service_asr_model', 'speech-test');
    final jobs = runner(client);
    expect((await jobs.asrConfigAndKey()).$2, isNull);
    final (asrOnly, _) = await jobs.asrConfigAndKey();
    await credentials.write(CredentialStore.asrKeyKey, 'speech-test-key');
    final (_, key) = await jobs.asrConfigAndKey();
    final result = await jobs.client.transcribe(
      cfg: asrOnly.copyWith(baseUrl: ''),
      apiKey: key,
      audio: Uint8List.fromList([1, 2]),
      filename: 'probe.wav',
    );
    expect(result.text, '梦见山下雨');
    expect(result.lowConfidenceSpans(), [(start: 0, end: 3)]);
    expect(requests, 1);
    expect(
      asrOnly
          .copyWith(asrBaseUrl: 'https://text.example.test/speech')
          .resolveAsrKey(null, 'text-test-key'),
      'text-test-key',
    );
  });

  test('后台续跑授权关闭时，重启恢复不发送任何材料', () async {
    var requests = 0;
    final jobs = runner(
      MockClient((_) async {
        requests++;
        return http.Response('', 500);
      }),
    );
    final id = await dreams.createDraft(
      transcriptClean: '梦见月亮',
      status: DreamStatus.pendingAi,
    );
    await settings.grant('text');
    await jobs.resumePending();
    expect(requests, 0);
    expect((await dreams.byId(id))?.status, DreamStatus.pendingAi);
  });

  test('整理前持久保存校对文本，迟到的提案无法覆盖更新版本', () async {
    final started = Completer<void>();
    final response = Completer<http.Response>();
    final jobs = runner(
      MockClient((req) async {
        expect(req.followRedirects, isFalse);
        expect(
          (jsonDecode(req.body) as Map)['messages'].last['content'],
          contains('校对文本'),
        );
        started.complete();
        return response.future;
      }),
    );
    final id = await dreams.createDraft(
      transcriptClean: '初稿',
      status: DreamStatus.review,
    );
    await settings.grant('text');
    final result = jobs.advance(id, manual: true, overrideText: '校对文本');
    await started.future;
    expect((await dreams.byId(id))?.text, '校对文本');
    await dreams.updateTranscript(id, '更新版本');
    response.complete(
      http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '{"title":"旧版标题"}'},
              },
            ],
          }),
        ),
        200,
      ),
    );
    expect((await result).ok, isFalse);
    final dream = (await dreams.byId(id))!;
    expect(dream.text, '更新版本');
    expect(dream.proposalJson, isNull);
    expect(dream.status, DreamStatus.review);
  });

  test('一笔事务回滚时并发写入仍可独立提交', () async {
    final started = Completer<void>();
    final release = Completer<void>();
    final first = db.transaction<void>(() async {
      await settings.set('first-test', 'pending');
      started.complete();
      await release.future;
      throw StateError('rollback');
    });
    final rolledBack = expectLater(first, throwsStateError);
    await started.future;
    final second = settings.set('second-test', 'saved');
    release.complete();
    await rolledBack;
    await second;
    expect(await settings.get('first-test'), isNull);
    expect(await settings.get('second-test'), 'saved');
  });
}
