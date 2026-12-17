// Explicit, billable integration check. Never reads a real archive or stored keys.
// READING_SET=baseline|revised|contrast|more|final|asr; set READING_TEXT
// or READING_AUDIO in the process environment. Run only on synthetic material.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:dream_archive/ai/client.dart';
import 'package:dream_archive/ai/errors.dart';
import 'package:dream_archive/ai/personal_reading.dart';
import 'package:dream_archive/ai/reading_archive.dart';
import 'package:dream_archive/data/db.dart';
import 'package:dream_archive/data/dream_repository.dart';
import 'package:dream_archive/data/kb_database.dart';
import 'package:dream_archive/data/kb_importer.dart';
import 'package:dream_archive/data/lin_yu.dart';

// Record public response fields only. No headers, reasoning trace or error bodies.
class ProbeClient extends http.BaseClient {
  final inner = http.Client();
  final calls = <Map<String, dynamic>>[];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.followRedirects ||
        !const {
          'https://api.deepseek.com/v1/chat/completions',
          'https://api.siliconflow.cn/v1/audio/transcriptions',
        }.contains(request.url.toString()))
      throw StateError('Route');
    final t = Stopwatch()..start();
    final response = await inner.send(request);
    final b = await response.stream.toBytes();
    final info = <String, dynamic>{
      'status': response.statusCode,
      'ms': t.elapsedMilliseconds,
    };
    calls.add(info);
    try {
      final m = jsonDecode(utf8.decode(b));
      if (response.statusCode == 200 && m['choices'] != null) {
        final c = m['choices'][0], msg = c['message'];
        info.addAll({
          'model': m['model'],
          'finish': c['finish_reason'],
          'input': m['usage']?['prompt_tokens'],
          'tokens': m['usage']?['completion_tokens'],
          'reasoning':
              m['usage']?['completion_tokens_details']?['reasoning_tokens'],
          'content': msg['content'],
        });
      } else if (response.statusCode != 200) {
        info['code'] = (m['error']?['code'] ?? m['code'])
            ?.toString()
            .replaceAll(RegExp(r'[^a-zA-Z_0-9]'), '');
      }
    } catch (_) {}
    return http.StreamedResponse(
      Stream.value(b),
      response.statusCode,
      headers: response.headers,
    );
  }

  @override
  void close() {
    inner.close();
  }
}

void main() {
  test('live virtual archive · fixed input and real adapters', () async {
    final phase = Platform.environment['READING_SET']!;
    final ids = switch (phase) {
      'baseline' || 'revised' => [1, 14, 5],
      'baseline2' => [14, 5],
      'contrast' => [1, 1, 48],
      'more' || 'final' || 'smoke' => [1, 14, 5, 2, 7, 22],

      'asr' => <int>[],
      _ => throw StateError('unknown set'),
    };
    final file = File('results053_$phase.json');
    final rows = <Map<String, dynamic>>[];
    void save(Map<String, dynamic> row) {
      rows.add(row);
      final s = const JsonEncoder.withIndent('  ').convert(rows);
      if (RegExp(r'sk-[A-Za-z0-9_-]{15,}').hasMatch(s))
        throw StateError('unexpected token');
      file.writeAsStringSync(s);
      print([
        row['dream'],
        row['ok'],
        row['error'],
        row['ms'],
        (row['calls'] as List)
            .map((e) => [e['status'], e['finish'], e['tokens'], e['code']])
            .toList(),
      ]);
    }

    const cfg = ServiceConfig(
      provider: 'openai-compatible',
      baseUrl: 'https://api.deepseek.com/v1',
      chatModel: 'deepseek-flash',
      embeddingModel: '',
      asrBaseUrl: 'https://api.siliconflow.cn/v1',
      asrModel: 'FunAudioLLM/SenseVoiceSmall',
    );
    final db = await DreamDb.openMemory();
    final kb = await KbDatabase.openMemory();
    await KbImporter(kb)
        .importFromJson(File('assets/kb/kb_snapshot.json').readAsStringSync());
    await LinYu.populate(
      dreams: DreamRepository(db),
      now: DateTime(2026, 12, 17, 10),
    );
    final archive = ReadingArchive(db, kb);
    String why(Object e) => e is AiException
        ? '${e.code.code} ${e.status} ${e.detail}'
        : e is ReadingIssue
        ? e.message
        : e.runtimeType.toString();
    if (phase == 'asr') {
      for (int i = 0; i < 3; i++) {
        final t = Stopwatch()..start(), httpc = ProbeClient();
        final row = <String, dynamic>{
          'dream': 'linyu_$i',
          'calls': httpc.calls,
          'ok': false,
        };
        try {
          final a = await AiClient(client: httpc).transcribe(
            cfg: cfg,
            apiKey: Platform.environment['READING_AUDIO']!,
            audio: File('assets/demo/linyu_$i.m4a').readAsBytesSync(),
            filename: 'demo.m4a',
            language: 'zh',
          );
          row['text'] = a.text;
          row['ok'] = a.text.trim().isNotEmpty;
        } catch (e) {
          row['error'] = why(e);
        }
        httpc.close();
        row['ms'] = t.elapsedMilliseconds;
        save(row);
        if (row['ok'] != true) break;
      }
    }
    for (int i = 0; i < ids.length; i++) {
      final p = await archive.load(ids[i]);
      final selected = phase == 'contrast' && i == 0
          ? {'P1'}
          : phase == 'contrast' && i == 1
          ? {'P1', 'H1', 'A1', 'D0'}
          : {...p.recommended, if (p.items['D1'] != null) 'D1'};
      final req = ReadingRequest(p, selected);
      final tap = ProbeClient();
      final row = <String, dynamic>{
        'dream': p.anchor.name,
        'id': ids[i],
        'request': jsonDecode(req.prompt()),
        'titles': {for (final t in req.lenses) t.id: t.title},
        'calls': tap.calls,
        'ok': false,
      };
      final t = Stopwatch()..start();
      try {
        final raw = await PersonalReading(archive, AiClient(client: tap)).run(
          req,
          cfg: cfg,
          apiKey: Platform.environment['READING_TEXT']!,
          demo: false,
          active: () => true,
        );
        row['answer'] = req.validate(raw);
        await archive.save(p, req.selected, raw);
        expect(
          req.validate((await archive.saved(p.anchor.id))!['result'] as String),
          row['answer'],
        );
        row['ok'] = true;
      } catch (e) {
        row['error'] = why(e);
      }
      for (final c in tap.calls.skip(1).take(1)) {
        try {
          req.validate(c['content'] as String);
        } catch (e) {
          c['invalid'] = e is FormatException ? e.message : 'invalid';
        }
      }
      tap.close();
      row['ms'] = t.elapsedMilliseconds;
      save(row);
      if (tap.calls.isEmpty || tap.calls.last['status'] != 200) break;
    }
    await kb.close();
    await db.close();
    expect(rows.every((e) => e['ok'] == true), isTrue);
  }, timeout: const Timeout(Duration(minutes: 8)));
}
