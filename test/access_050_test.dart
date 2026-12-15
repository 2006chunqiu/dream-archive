import 'dart:typed_data';
import 'dart:async';

import 'package:dream_archive/ai/client.dart';
import 'package:dream_archive/ai/errors.dart';
import 'package:dream_archive/data/db.dart';
import 'package:dream_archive/data/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const cfg = ServiceConfig(
    provider: 'trial',
    baseUrl: 'https://a.invalid/v1',
    chatModel: 't',
    embeddingModel: 'e',
    asrModel: 'a',
  );
  late DreamDb db;
  late SettingsRepository settings;
  late AiClient client;
  var sent = 0;
  final denied = throwsA(
    isA<AiException>().having((e) => e.code, 'code', AiErrorCode.revoked),
  );
  setUp(() async {
    db = await DreamDb.openMemory();
    settings = SettingsRepository(db);
    sent = 0;
    for (final e in cfg.toJson().entries) {
      await settings.set('service_${e.key}', e.value);
    }
    client = AiClient(
      authorize: settings.allows,
      client: MockClient((req) async {
        sent++;
        return http.Response(
          '{"choices":[{"message":{"content":"ok"}}],"data":[{"embedding":[1,0]}],"text":"hi"}',
          200,
        );
      }),
    );
  });
  tearDown(() async => db.close());
  Future<String> send(String feature) => client.chat(
    cfg: cfg,
    apiKey: 'invite',
    user: 'secret',
    system: 'test',
    feature: feature,
  );
  test(
    'revocation stops all text features, ASR and embeddings before HTTP',
    () async {
      await settings.grant('text');
      expect(await send('continuation'), 'ok');
      await settings.grant('embedding');
      await settings.revoke('text');
      for (final feature in [
        'continuation',
        'observation',
        'classify',
        'reflection',
        'knowledge_interpretation',
        'compare',
        'extract',
      ]) {
        await expectLater(send(feature), denied);
      }
      await expectLater(
        client.transcribe(
          cfg: cfg,
          apiKey: 'invite',
          audio: Uint8List(3),
          filename: 'a.wav',
        ),
        denied,
      );
      await expectLater(
        client.embed(cfg: cfg, apiKey: 'invite', text: 'x'),
        denied,
      );
      expect(sent, 1);
    },
  );
  test('stale route and separate embedding permission', () async {
    await settings.grant('text');
    await expectLater(
      client.embed(cfg: cfg, apiKey: 'invite', text: 'x'),
      denied,
    );
    await settings.grant('embedding');
    expect(await client.embed(cfg: cfg, apiKey: 'invite', text: 'x'), [1, 0]);
    await settings.set('service_base_url', 'https://b.invalid/v1');
    await expectLater(send('observation'), denied);
    expect(sent, 1);
  });
  test('ignore in-flight answer after revocation', () async {
    final start = Completer<void>(), done = Completer<void>();
    await settings.grant('text');
    client = AiClient(
      authorize: settings.allows,
      client: MockClient((req) async {
        start.complete();
        await done.future;
        return http.Response('{}', 200);
      }),
    );
    final pending = expectLater(send('continuation'), denied);
    await start.future;
    await settings.revoke('text');
    done.complete();
    await pending;
  });
}
