import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dream_archive/data/kb_database.dart';
import 'package:dream_archive/data/kb_importer.dart';
import 'package:dream_archive/services/kb_update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final manifestUrl = Uri.parse('https://kb.example.test/public/manifest.json');
  late KbDatabase kb;
  late String bundled;
  late KbImporter importer;

  setUp(() async {
    bundled = await File('assets/kb/kb_snapshot.json').readAsString();
    kb = await KbDatabase.openMemory();
    addTearDown(kb.close);
    importer = KbImporter(kb);
    final initial = await importer.importFromJson(bundled);
    expect(initial.ok, isTrue, reason: initial.error);
    await kb.run(
      'INSERT INTO kb_feedback(card_id, revision, type, created_at) '
      'VALUES (?, ?, ?, ?)',
      ['retired-card', 1, 'source_invalid', '2026-12-07'],
    );
  });

  Map<String, dynamic> release() =>
      (jsonDecode(bundled) as Map<String, dynamic>)
        ..['kb_version'] = 'test-remote-01';

  Map<String, Object> manifest(List<int> body) => {
    'kb_version': 'test-remote-01',
    'schema_version': 1,
    'release_number': 1,
    'minimum_app_build': 10,
    'snapshot': 'kb-test.json',
    'size': body.length,
    'sha256': sha256.convert(body).toString(),
  };

  test('已校验的知识包可更新，保留本地反馈并跳过已安装版本', () async {
    final body = utf8.encode(jsonEncode(release()));
    final requests = <Uri>[];
    final service = KbUpdateService(
      kb,
      clientFactory: () => MockClient((req) async {
        requests.add(req.url);
        expect(req.followRedirects, isFalse);
        return req.url == manifestUrl
            ? http.Response(jsonEncode(manifest(body)), 200)
            : http.Response.bytes(body, 200);
      }),
    );

    final result = await service.update(manifestUrl, appBuild: 10);
    expect(result?.ok, isTrue, reason: result?.error);
    expect(result?.version, 'test-remote-01');
    expect(result?.cards, (release()['cards'] as List).length);
    expect(await kb.installedReleaseNumber(), 1);
    expect(await kb.query('SELECT card_id FROM kb_feedback'), [
      {'card_id': 'retired-card'},
    ]);
    expect(await service.update(manifestUrl, appBuild: 10), isNull);
    expect(requests, [
      manifestUrl,
      manifestUrl.resolve('kb-test.json'),
      manifestUrl,
    ]);
    expect((await importer.importFromJson(bundled)).ok, isFalse);
  });

  test('兼容性、地址和校验失败时保留旧库', () async {
    final body = utf8.encode(jsonEncode(release()));
    final payload = manifest(body);
    final requests = <Uri>[];
    final service = KbUpdateService(
      kb,
      clientFactory: () => MockClient((req) async {
        requests.add(req.url);
        return req.url == manifestUrl
            ? http.Response(jsonEncode(payload), 200)
            : http.Response.bytes(utf8.encode('tampered'), 200);
      }),
    );

    await expectLater(
      service.update(manifestUrl, appBuild: 9),
      throwsFormatException,
    );
    expect(requests, [manifestUrl]);
    payload['snapshot'] = '//other.example.test/kb-test.json';
    await expectLater(
      service.update(manifestUrl, appBuild: 10),
      throwsFormatException,
    );
    expect(requests, [manifestUrl, manifestUrl]);
    payload['snapshot'] = 'kb-test.json';
    await expectLater(
      service.update(manifestUrl, appBuild: 10),
      throwsFormatException,
    );
    expect(requests.last, manifestUrl.resolve('kb-test.json'));
    expect(await kb.installedReleaseNumber(), 0);
    expect(await kb.query('SELECT * FROM kb_feedback'), hasLength(1));
  });

  test('导入中途发现无效修订时回滚，旧卡和本地反馈仍在', () async {
    final invalid = release();
    final cards = invalid['cards'] as List<dynamic>;
    final original = await kb.card(cards.first['id'] as String);
    expect(original, isNotNull);
    cards.first['current_revision'] = 99;
    final result = await importer.importFromJson(
      jsonEncode(invalid),
      releaseNumber: 1,
    );

    expect(result.ok, isFalse);
    expect(await kb.installedReleaseNumber(), 0);
    expect((await kb.card(original!.id))?.revision, original.revision);
    expect(await kb.query('SELECT * FROM kb_feedback'), hasLength(1));
  });

  test('并发导入时以较新的发布编号为准', () async {
    final first = release()..['kb_version'] = 'test-newer';
    final second = release()..['kb_version'] = 'test-older';
    final results = await Future.wait([
      importer.importFromJson(jsonEncode(first), releaseNumber: 3),
      importer.importFromJson(jsonEncode(second), releaseNumber: 2),
    ]);
    expect(results.first.ok, isTrue, reason: results.first.error);
    expect(results.last.ok, isFalse);
    expect(await kb.installedReleaseNumber(), 3);
  });
}
