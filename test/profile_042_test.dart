import 'dart:io';
import 'dart:typed_data';

import 'package:dream_archive/core/models.dart';
import 'package:dream_archive/data/lin_yu.dart';
import 'package:dream_archive/data/db.dart';
import 'package:dream_archive/data/dream_repository.dart';
import 'package:dream_archive/data/dream_profile.dart';
import 'package:dream_archive/platform/storage.dart';
import 'package:dream_archive/services/app_scope.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 1, 4, 10);
  test('虚拟账号全量写入，原话、统计、创作和日期均可追溯', () async {
    final db = await DreamDb.openMemory();
    addTearDown(db.close);
    final repo = DreamRepository(db);
    await LinYu.populate(dreams: repo, now: now);
    final full = (await DreamProfile.load(db, days: null, now: now)).current;
    expect(full.count, 48);
    expect(full.nights, 47);
    expect(full.cast.length, 6);
    expect(full.dreams.map((d) => d.text).toSet().length, 48);
    expect(
      full.dreams.every(
        (d) =>
            d.symbols.isNotEmpty &&
            d.symbols.values.every((q) => q.isNotEmpty && d.text.contains(q)),
      ),
      true,
    );
    expect(full.dreams.every((d) => d.highlight.isNotEmpty), true);
    expect(full.duets, isNotEmpty);
    final month = await DreamProfile.load(db, now: now);
    expect(month.current.top?.name, '海');
    expect(month.previous!.enough, true);
    final week = await DreamProfile.load(db, now: now, days: 7);
    expect(week.start, '2025-12-29');
    expect(week.current.count, 8);
    expect(week.current.nights, 7);
    expect((await db.query('SELECT * FROM creations')).length, 8);
    expect((await db.query('SELECT * FROM followups')).length, 12);
    expect(await db.query('PRAGMA foreign_key_check'), isEmpty);
    await expectLater(LinYu.populate(dreams: repo, now: now), throwsStateError);
  });
  test('画像按原梦去重，拒绝混入草稿、示例或未来记录，编辑删除后重算', () async {
    final db = await DreamDb.openMemory();
    addTearDown(db.close);
    final repo = DreamRepository(db);
    for (int i = 0; i < 6; i++) {
      final id = await repo.createDraft(
        transcriptClean: '海上有船',
        isSample: i == 1,
      );
      if (i != 2)
        await repo.confirm(
          id: id,
          proposal: DreamProposal(
            mood: 'tense',
            symbols: [
              ProposedSymbol(name: '海', kind: 'place', quote: '海'),
              ProposedSymbol(name: '海', kind: 'object', quote: '海'),
            ],
            people: [
              ProposedPerson(alias: '甲'),
              ProposedPerson(alias: '乙'),
            ],
          ),
        );
      await db.run("UPDATE dreams SET night_date=? WHERE id=?", [
        i == 3 ? '2026-01-05' : '2026-01-03',
        id,
      ]);
    }
    final a = (await DreamProfile.load(db, now: now)).current;
    expect(a.count, 3);
    expect(a.nights, 1);
    expect(a.enough, false);
    expect(a.themes.single.dreams.length, 3);
    expect(a.cast.first.dreams.length, 3);
    await repo.updateContent(id: 1, clean: '列车驶入森林', symbols: [], people: []);
    final b = (await DreamProfile.load(db, now: now)).current;
    expect(
      b.themes.firstWhere((e) => e.name == '森林').dreams.single.literal,
      true,
    );
    await repo.deleteDream(1);
    final c = (await DreamProfile.load(db, now: now)).current;
    expect(c.count, 2);
    expect(c.themes.single.name, '海');
    final early = await DreamProfile.load(db, now: DateTime(2026, 1, 4, 3));
    expect(early.end, '2026-01-03');
  });
  test('账号切换使用独立数据、凭据和目录，主账号不变，模拟转写标明来源', () async {
    final dir = await Directory.systemTemp.createTemp('profile042');
    final main = await AppScope.boot(localStorage: await AppStorage.at(dir));
    addTearDown(() async {
      main.dispose();
      await main.recorder.dispose();
      await main.kb.close();
      await main.db.close();
      await dir.delete(recursive: true);
    });
    final mine = await main.dreams.createDraft(transcriptClean: '私人片段');
    await main.settings.set('test_secret', '只属于主档案');
    await main.credentials.write('marker', 'primary');
    final demo = await AppScope.boot(demo: true);
    await LinYu.populate(dreams: demo.dreams, now: now);
    expect(AppScope.I, same(main));
    expect(demo.storage.root.path, isNot(dir.path));
    expect(await demo.settings.get('test_secret'), isNull);
    expect(await demo.credentials.read('marker'), isNull);
    expect((await demo.settings.bookmarkedCards()).length, 6);
    final asr = await demo.client.transcribe(
      cfg: await demo.jobs.config(),
      apiKey: null,
      audio: Uint8List(4),
      filename: 'sample',
    );
    expect(asr.text, contains('非录音内容'));
    await demo.settings.clearAllPersonal();
    await demo.closeDemo();
    expect(await demo.storage.root.exists(), false);
    expect(await main.credentials.read('marker'), 'primary');
    expect((await main.dreams.byId(mine))?.text, '私人片段');
    expect(await main.settings.bookmarkedCards(), isEmpty);
  });
}
