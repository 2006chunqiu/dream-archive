// Optional loopback experiment with three synthetic WAV fixtures only.
// flutter test --no-pub tool/live_probe.dart
import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:dream_archive/ai/client.dart';
import 'package:dream_archive/ai/prompts.dart';
import 'package:dream_archive/ai/validation.dart';
import 'package:dream_archive/data/motif_words.dart';
import 'package:dream_archive/data/db.dart';
import 'package:dream_archive/data/settings_repository.dart';

void main() {
  test('synthetic speech → expiring trial → live extraction', () async {
    final cfg = ServiceConfig(
      provider: 'trial',
      baseUrl: 'http://127.0.0.1:18787/v1',
      chatModel: 'trial-chat',
      embeddingModel: 'trial-embed',
      asrModel: 'trial-asr',
    );
    final db = await DreamDb.openMemory();
    final s = SettingsRepository(db);
    for (final e in cfg.toJson().entries) {
      await s.set('service_${e.key}', e.value);
    }
    await s.grant('text');
    await s.grant('asr');
    final client = AiClient(authorize: s.allows);
    final key = Platform.environment['BENCH_TOKEN']!;
    final data = <Map<String, dynamic>>[];
    for (int i = 0; i < 3; i++) {
      final f = File('${Platform.environment["BENCH_FIXTURES"]}/probe$i.wav');
      final t = Stopwatch()..start();
      final a = await client.transcribe(
        cfg: cfg,
        apiKey: key,
        audio: await f.readAsBytes(),
        filename: 'fixture.wav',
      );
      expect(a.text, isNotEmpty);
      final ms = t.elapsedMilliseconds;
      final r = await client.chat(
        cfg: cfg,
        apiKey: key,
        system: Prompts.extractSystem,
        user: '材料：\n${a.text}',
        feature: 'extract',
        temperature: .2,
      );
      final j = extractJsonObject(r);
      final proposal = j == null ? null : ExtractValidator.validate(j, a.text);
      final row = {
        'sample': i,
        'asrMs': ms,
        'aiMs': t.elapsedMilliseconds - ms,
        'text': a.text,
        'literal': MotifWords.tags(a.text).map((e) => e.name).toList(),
        'extraction': proposal?.toJson(),
      };
      data.add(row);
      await File('experiment.json')
          .writeAsString(const JsonEncoder.withIndent('  ').convert(data));
    }
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
