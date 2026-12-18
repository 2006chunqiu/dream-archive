import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dream_archive/data/restore.dart';
import 'package:dream_archive/ui/me/me_page.dart';
import 'package:dream_archive/services/app_scope.dart';
import 'package:dream_archive/platform/storage.dart';
import 'package:dream_archive/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppScope one, two;
  late Directory base;
  late Map<String, Uint8List> files;
  Uint8List asBytes(String s) => Uint8List.fromList(utf8.encode(s));
  setUp(() async {
    base = await Directory.systemTemp.createTemp('copy_test');
    Future<AppScope> start(String dir) async => AppScope.boot(
      localStorage: await AppStorage.at(Directory('${base.path}/$dir')),
    );
    one = await start('old');
    two = await start('new');
    await File('assets/demo/linyu_0.m4a')
        .copy(one.storage.absolute('recordings/test.m4a'));
    final id = await one.dreams.createDraft(
      transcriptClean: '月台上的海🌊',
      audioPath: 'recordings/test.m4a',
      status: DreamStatus.ready,
    );
    await one.misc.linkSeries(id, await one.misc.createSeries('沿海'));
    final obj = await Exporter(one).prepare(includeAudio: true);
    files = {
      for (final e in (obj['texts'] as Map).entries) e.key: asBytes(e.value),
      for (final e in (obj['audio'] as Map).entries)
        e.key: File(e.value).readAsBytesSync(),
    };
  });
  tearDown(() async {
    for (final scope in [one, two]) {
      scope.dispose();
      await scope.kb.close();
      await scope.db.close();
    }
    await base.delete(recursive: true);
  });
  test('恢复保留中文、音频和连载，拒绝覆盖', () async {
    final copy = LocalCopy.parse(files);
    await copy.apply(two.db, two.storage);
    final d = (await two.dreams.list()).single;
    expect(d.transcriptClean, '月台上的海🌊');
    expect(d.seriesId, isNotNull);
    expect(
      File(two.storage.absolute(d.audioPath!)).readAsBytesSync(),
      copy.clips.values.single,
    );
    await expectLater(copy.apply(two.db, two.storage), throwsStateError);
    expect(two.storage.recordingsDir.listSync().length, 1);
  });
  test('恢复后立即能用三字以上原文全文检索', () async {
    await LocalCopy.parse(files).apply(two.db, two.storage);
    expect((await two.dreams.search('月台上的海')).length, 1);
  });
  test('不接收意外路径、演示包或错误录音头', () {
    expect(
      () => LocalCopy.parse({...files, '../escape': Uint8List(1)}),
      throwsFormatException,
    );
    final k = files.keys.firstWhere((s) => s.endsWith('m4a'));
    expect(
      () => LocalCopy.parse({...files, k: Uint8List(4)}),
      throwsFormatException,
    );
    files['manifest.json'] = asBytes(
      utf8.decode(files['manifest.json']!).replaceAll('personal', 'demo'),
    );
    expect(() => LocalCopy.parse(files), throwsFormatException);
  });
  test('关联损坏时撤销录音和数据库写入', () async {
    final c = jsonDecode(utf8.decode(files['context.json']!));
    c['followups'] = [
      {'dream_id': 99},
    ];
    files['context.json'] = asBytes(jsonEncode(c));
    await expectLater(
      LocalCopy.parse(files).apply(two.db, two.storage),
      throwsA(anything),
    );
    expect(await two.dreams.list(), isEmpty);
    expect(await two.db.query('SELECT id FROM dream_series'), isEmpty);
    expect(two.storage.recordingsDir.listSync(), isEmpty);
  });
}
