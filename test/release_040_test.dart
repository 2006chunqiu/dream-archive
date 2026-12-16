import 'dart:io';
import 'dart:typed_data';

import 'package:dream_archive/ai/redaction.dart';
import 'package:dream_archive/core/models.dart';
import 'package:dream_archive/data/db.dart';
import 'package:dream_archive/data/dream_repository.dart';
import 'package:dream_archive/data/kb_database.dart';
import 'package:dream_archive/data/kb_importer.dart';
import 'package:dream_archive/data/kb_schema.dart';
import 'package:dream_archive/data/night_review.dart';
import 'package:dream_archive/data/settings_repository.dart';
import 'package:dream_archive/ui/create/postcard.dart';
import 'package:dream_archive/ui/sculpture.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final snapshot = File('assets/kb/kb_snapshot.json').readAsStringSync();
  group('离线知识包', () {
    late KbDatabase kb;
    setUp(() async {
      kb = await KbDatabase.openMemory();
      final result = await KbImporter(kb).importFromJson(snapshot);
      expect(result.ok, true, reason: result.error);
    });
    tearDown(() async {
      await kb.close();
    });
    test('每个概念都有发布内容，每张卡都有出处', () async {
      expect((await kb.stats())['cards'], 332);
      final cards = await kb.search('', limit: 400);
      expect(cards.map((v) => v.card.conceptId).toSet().length, 160);
      for (final h in cards) {
        expect(h.card.evidences, isNotEmpty, reason: h.card.id);
      }
      expect(await kb.query('PRAGMA foreign_key_check'), isEmpty);
    });
    test('先分类再截断，短语中可匹配别名', () async {
      expect(
        (await kb.search('', kind: 'science', limit: 1)).single.card.kind,
        'science',
      );
      expect((await kb.search('我在地铁站台赶火车')).first.card.conceptId, 'train');
      expect(
        (await kb.search('枕中记', kind: 'religion_lit')).first.card.conceptId,
        'pillow',
      );
      expect((await kb.search('黄粱一梦')).first.card.conceptId, 'pillow');
    });
    test('原创题、星座、目录和摘要导读不能当作已核实的 AI 证据', () async {
      final cards = (await kb.search('', limit: 400)).map((h) => h.card);
      expect(cards.where((c) => c.isGuide), hasLength(160));
      final practices = cards.where(
        (c) => c.kind == 'reflection' && !c.isGuide,
      );
      expect(practices.length, 51);
      expect(
        cards
            .where(
              (c) =>
                  c.kind == 'astrology' ||
                  c.kind == 'reflection' ||
                  c.evidenceState != 'verbatim',
            )
            .any((c) => c.canSupportAiClaim),
        false,
      );
      expect(
        cards.any((c) => c.canSupportAiClaim && c.kind == 'religion_lit'),
        true,
      );
    });
  });
  test('旧版知识库扩展来源类型后保留旧数据和反馈', () async {
    final root = await Directory.systemTemp.createTemp('kb_040_');
    final path = '${root.path}/kb.sqlite';
    final old = await KbDatabase.open(path);
    await old.run('PRAGMA foreign_keys=OFF');
    for (final table in ['kb_cards', 'kb_sources']) {
      await old.run('DROP TABLE $table');
      await old.run(
        KbSchema.createStatements
            .singleWhere(
              (s) => s.contains('CREATE TABLE IF NOT EXISTS $table ('),
            )
            .replaceAll("'reflection',", ''),
      );
    }
    await old.run(
      "INSERT INTO kb_sources(id,kind,title,created_at) VALUES('a','science','旧记录','today')",
    );
    await old.run(
      "INSERT INTO kb_feedback(card_id,revision,type,created_at) VALUES ('old',1,'other','today')",
    );
    await old.close();
    final current = await KbDatabase.open(path);
    try {
      expect(await current.query('SELECT * FROM kb_sources'), hasLength(1));
      expect((await KbImporter(current).importFromJson(snapshot)).ok, true);
      expect(await current.query('SELECT * FROM kb_feedback'), hasLength(1));
      expect(await current.query('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      await current.close();
      await root.delete(recursive: true);
    }
  });
  group('个人数据', () {
    late DreamDb db;
    late DreamRepository repo;
    late SettingsRepository settings;
    setUp(() async {
      db = await DreamDb.openMemory();
      repo = DreamRepository(db);
      settings = SettingsRepository(db);
    });
    tearDown(() async {
      await db.close();
    });
    test('七夜跨年、同夜计数、排除示例和草稿，组合条件能回到原梦', () async {
      for (int i = 0; i < 6; i++) {
        final id = await repo.createDraft(
          transcriptClean: '乘船',
          isSample: i == 4,
        );
        await db.run('UPDATE dreams SET night_date=? WHERE id=?', [
          [
            '2026-12-25',
            '2026-12-26',
            '2027-01-01',
            '2027-01-01',
            '2027-01-01',
            '2027-01-01',
          ][i],
          id,
        ]);
        if (i == 5) continue;
        await repo.confirm(
          id: id,
          proposal: DreamProposal(
            mood: i == 2 ? 'calm' : 'joy',
            symbols: [ProposedSymbol(name: '船', kind: 'object', quote: '船')],
          ),
        );
      }
      await db.run(
        "INSERT INTO pre_sleep_logs(log_date,highlight,created_at) VALUES('2027-01-01','元旦','today')",
      );
      final r = await NightReview.load(repo, DateTime(2027, 1, 1));
      expect(r.nights, 2);
      expect(r.dreams.length, 3);
      expect(r.counts, [1, 0, 0, 0, 0, 0, 2]);
      expect(r.images['船'], hasLength(3));
      expect(
        r.matching(key: '2027-01-01', image: '船', mood: '平静'),
        hasLength(1),
      );
      expect(r.notes['2027-01-01'], '元旦');
    });
    test('收藏可取消，清空个人数据会清除收藏并保留录音清理任务', () async {
      await settings.markCard('abc', true);
      expect(await SettingsRepository(db).bookmarkedCards(), {'abc'});
      await settings.markCard('abc', false);
      expect(await settings.bookmarkedCards(), isEmpty);
      await settings.markCard('another', true);
      await repo.createDraft(audioPath: 'recordings/original.m4a');
      await repo.createDraft(isSample: true);
      await settings.clearAllPersonal();
      expect(await settings.bookmarkedCards(), isEmpty);
      expect(await repo.count(includeSample: true), 1);
      expect(
        await db.query(
          "SELECT key FROM app_settings WHERE key LIKE 'pending_cleanup_%'",
        ),
        hasLength(1),
      );
      final resolver = DreamRepository.fileResolver;
      try {
        DreamRepository.fileResolver = (path) async =>
            throw const FileSystemException();
        await repo.drainCleanupQueue((s) => s);
        expect(
          await db.query(
            "SELECT key FROM app_settings WHERE key LIKE 'pending_cleanup_%'",
          ),
          hasLength(1),
        );
      } finally {
        DreamRepository.fileResolver = resolver;
      }
    });
  });
  test('分享文本、文件名和主题不使用原始姓名与联系方式', () {
    final card = DreamPostcard(
      Redactor.apply('小南打来电话 13812345678', knownPeople: ['小南']),
    );
    expect(card.message().text, isNot(contains('小南')));
    expect(card.message().text, isNot(contains('13812345678')));
    expect(card.message().subject, '梦境卡片');
    expect(card.picture(Uint8List(10)).text, isNull);
    expect(card.picture(Uint8List(10)).fileNameOverrides!.single, 'dream.png');
    expect(card.message().text, isNot(contains('AI 生成')));
  });
  testWidgets('可生成 PNG，过长时降级且不裁切正文', (t) async {
    final card = DreamPostcard(Redactor.apply('群山之上有一艘船。'));
    final image = await t.runAsync(() => card.render());
    expect(image!.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    expect(await DreamPostcard(Redactor.apply('海' * 1201)).render(), isNull);
  });
  testWidgets('五种实体可绘制、旋转和放大，减少动态效果时停止自动动画', (t) async {
    for (final relic in Relic.values) {
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(body: Sculpture(relic, size: 108)),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.drag(find.byType(Sculpture), const Offset(30, 0));
      await t.pumpAndSettle();
      await t.tap(find.byType(Sculpture));
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text(relic.title), findsOneWidget);
      await t.tap(find.text('收起'));
      await t.pumpAndSettle();
    }
  });
}
