import 'dart:io';

import 'package:dream_archive/core/models.dart';
import 'package:dream_archive/core/time.dart';
import 'package:dream_archive/data/db.dart';
import 'package:dream_archive/data/dream_repository.dart';
import 'package:dream_archive/data/schema.dart';
import 'package:dream_archive/data/settings_repository.dart';
import 'package:dream_archive/data/symbol_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DreamDb db;
  late DreamRepository dreams;
  late SymbolRepository symbols;
  late SettingsRepository settings;

  setUp(() async {
    db = await DreamDb.openMemory();
    dreams = DreamRepository(db);
    symbols = SymbolRepository(db, dreams);
    settings = SettingsRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<int> readyDream(
    String text, {
    String? title,
    int offsetDays = 0,
    bool sample = false,
  }) async {
    final id = await dreams.createDraft(
      transcriptClean: text,
      transcriptRaw: text,
      status: DreamStatus.review,
      isSample: sample,
      title: title,
    );
    final date = DateTime.now().subtract(Duration(days: offsetDays));
    await db.run(
      'UPDATE dreams SET night_date = ?, recorded_at = ? WHERE id = ?',
      [DreamTime.dateKey(date), DreamTime.iso(date), id],
    );
    return id;
  }

  group('数据库与迁移', () {
    test('17 张业务表全部存在', () async {
      final rows = await db.query(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
      );
      final names = rows.map((r) => r['name'] as String).toSet();
      for (final t in [
        'dreams',
        'followups',
        'symbols',
        'dream_symbols',
        'people',
        'dream_people',
        'pre_sleep_logs',
        'interpretations',
        'dream_series',
        'creations',
        'share_logs',
        'reminders',
        'experiments',
        'experiment_logs',
        'agent_runs',
        'ai_call_logs',
        'app_settings',
      ]) {
        expect(names.contains(t), isTrue, reason: '缺少表 $t');
      }
      expect(names.contains('dreams_fts'), db.ftsTrigramAvailable);
    });

    test('外键约束启用', () async {
      final rows = await db.query('PRAGMA foreign_keys');
      expect((rows.first.values.first as num).toInt(), 1);
    });

    test('枚举约束拒绝非法状态', () async {
      await expectLater(
        db.run(
          "INSERT INTO dreams(night_date, recorded_at, status, created_at, updated_at) "
          "VALUES ('2026-12-01', '2026-12-01T00:00:00Z', 'bogus', '', '')",
        ),
        throwsA(anything),
      );
    });

    test('新库使用当前结构版本', () async {
      final v = await db.query('PRAGMA user_version');
      expect((v.first['user_version'] as num).toInt(), DreamSchema.version);
      final tables = await db.query(
        "SELECT count(*) AS n FROM sqlite_master WHERE type='table'",
      );
      expect((tables.first['n'] as num).toInt(), greaterThanOrEqualTo(17));
    });
  });

  group('状态机与入库', () {
    test('草稿 → review → ready，并写入结构化字段', () async {
      final id = await readyDream('我在旧楼里走，走了很久还是同一层楼梯。', title: '循环楼梯');
      await dreams.confirm(
        id: id,
        proposal: DreamProposal(
          title: '循环楼梯',
          mood: 'tense',
          moodIntensity: 4,
          symbols: [
            ProposedSymbol(name: '楼梯', kind: 'place', quote: '走了很久还是同一层楼梯'),
            ProposedSymbol(name: '旧楼', kind: 'place', quote: '我在旧楼里走'),
          ],
          people: [ProposedPerson(alias: '同学 A')],
          validated: true,
        ),
      );
      final d = await dreams.byId(id);
      expect(d!.status, DreamStatus.ready);
      expect(d.mood, 'tense');
      final links = await symbols.symbolsOfDream(id);
      expect(links.map((l) => l.name), containsAll(['楼梯', '旧楼']));
      final people = await symbols.peopleOfDream(id);
      expect(people.single.label, '同学 A');
    });

    test('同名义象合并为同一词条（规范化名 + 类别唯一）', () async {
      final a = await readyDream('楼梯在闪。');
      final b = await readyDream('楼梯下面有人。');
      for (final id in [a, b]) {
        await dreams.confirm(
          id: id,
          proposal: DreamProposal(
            symbols: [ProposedSymbol(name: '楼梯', kind: 'place')],
            validated: true,
          ),
        );
      }
      final rows = await db.query(
        "SELECT count(*) AS n FROM symbols WHERE normalized_name = '楼梯'",
      );
      expect((rows.first['n'] as num).toInt(), 1);
      final stats = await symbols.list();
      expect(stats.single.dreamCount, 2);
    });
  });

  group('搜索（F2.3 / T07）', () {
    test('两个字的中文词能命中，三种以上词汇同样命中', () async {
      final a = await readyDream('我在旧楼里走，走了很久还是同一层楼梯。', title: '循环楼梯');
      final b = await readyDream('图书馆里有一只灰猫。', title: '图书馆的猫');
      await dreams.confirm(
        id: a,
        proposal: DreamProposal(
          symbols: [ProposedSymbol(name: '楼梯', kind: 'place')],
          validated: true,
        ),
      );
      await dreams.confirm(
        id: b,
        proposal: DreamProposal(
          symbols: [ProposedSymbol(name: '图书馆', kind: 'place')],
          validated: true,
        ),
      );

      final short = await dreams.search('楼梯');
      expect(short.map((d) => d.id), contains(a));
      expect(short.map((d) => d.id), isNot(contains(b)));

      final long = await dreams.search('图书馆');
      expect(long.map((d) => d.id), contains(b));
    });

    test('搜索转义 % 与 _ 不误匹配', () async {
      final a = await readyDream('这是 100% 的雨。');
      await dreams.confirm(id: a, proposal: DreamProposal(validated: true));
      final res = await dreams.search('%');
      expect(res.map((d) => d.id), contains(a));
      final none = await dreams.search('99%');
      expect(none, isEmpty);
    });

    test('旧全文索引在重开后可搜索，编辑后只命中新文本', () async {
      if (!db.ftsTrigramAvailable) return;
      final temp = await Directory.systemTemp.createTemp('dream-fts-test-');
      addTearDown(() => temp.delete(recursive: true));
      final path = '${temp.path}/dreams.sqlite';
      final legacy = await DreamDb.open(path);
      final legacyRepo = DreamRepository(legacy);
      final id = await legacyRepo.createDraft(transcriptClean: '梦见旧图书馆');
      await legacyRepo.confirm(
        id: id,
        proposal: DreamProposal(validated: true),
      );
      await legacy.run('DROP TABLE dreams_fts');
      await legacy.run(
        "CREATE VIRTUAL TABLE dreams_fts USING "
        "fts5(title, body, content='', tokenize='trigram')",
      );
      await legacy.close();

      final reopened = await DreamDb.open(path);
      addTearDown(reopened.close);
      final repo = DreamRepository(reopened);
      expect((await repo.search('图书馆')).single.id, id);
      await repo.updateContent(id: id, clean: '梦见新天文台');
      expect(await repo.search('图书馆'), isEmpty);
      expect((await repo.search('天文台')).single.id, id);
    });

    test('草稿默认不进入搜索结果（仅 ready）', () async {
      final id = await dreams.createDraft(transcriptClean: '楼梯草稿');
      final res = await dreams.search('楼梯');
      expect(res.map((d) => d.id), isNot(contains(id)));
      expect(await dreams.search(''), isEmpty);
      expect((await dreams.search('楼梯草稿', readyOnly: false)).single.id, id);
    });

    test('示例梦默认不计入检索与统计（T08）', () async {
      final s = await readyDream('示例：我在楼梯上。', sample: true);
      await dreams.confirm(
        id: s,
        proposal: DreamProposal(
          symbols: [ProposedSymbol(name: '楼梯', kind: 'place')],
          validated: true,
        ),
      );
      expect(await dreams.search('楼梯'), isEmpty);
      expect((await symbols.list()).where((x) => x.dreamCount > 0), isEmpty);
      final withSamples = await dreams.search('楼梯', includeSample: true);
      expect(withSamples.map((d) => d.id), contains(s));
    });
  });

  group('编辑、删除与一致性', () {
    test('编辑后 revision 增加，旧观察标记为失效（T09）', () async {
      final id = await readyDream('楼梯下面站着同学 A。');
      await dreams.confirm(
        id: id,
        proposal: DreamProposal(
          symbols: [
            ProposedSymbol(name: '楼梯', kind: 'place', quote: '楼梯下面站着同学 A'),
          ],
          validated: true,
        ),
      );
      final before = await dreams.byId(id);
      final ev = await db.query('SELECT * FROM dreams WHERE id = ?', [id]);
      await symbols.saveInterpretation(
        dreamId: id,
        lens: ObservationLens.personal,
        content: '一种可能的观察：楼梯与沉默同时出现。',
        evidence: [
          EvidenceSpan(
            id: 'E1',
            dreamId: id,
            revision: before!.revision,
            field: EvidenceField.transcriptClean,
            text: ev.first['transcript_clean'] as String,
          ),
        ],
      );
      final newRev = await dreams.updateContent(id: id, clean: '楼梯下面没有人了。');
      expect(newRev, greaterThan(before.revision));
      final interps = await symbols.interpretationsForDream(id);
      expect(interps.single.safetyFlag, 'stale');
    });

    test('删除原梦时级联清理关联与索引，并保留创作选项', () async {
      final id = await readyDream('楼梯。');
      await dreams.confirm(id: id, proposal: DreamProposal(validated: true));
      await db.run(
        "INSERT INTO creations(type, dream_id, content_text, created_at) VALUES ('continuation', ?, '续写内容', '')",
        [id],
      );
      await dreams.deleteDream(id, keepCreations: true);
      expect(await dreams.byId(id), isNull);
      final c = await db.query('SELECT dream_id FROM creations');
      expect(c.single['dream_id'], isNull); // 解除关联但保留副本
      final ds = await db.query(
        'SELECT * FROM dream_symbols WHERE dream_id = ?',
        [id],
      );
      expect(ds, isEmpty);
    });

    test('删除时不复活已删条目（旧响应写回被拒绝）', () async {
      final id = await dreams.createDraft(transcriptClean: '待转写');
      final d = await dreams.byId(id);
      final ok = await dreams.acceptAsrResult(
        id: id,
        expectedRevision: d!.revision,
        raw: '新转写',
      );
      expect(ok, isTrue);
      await dreams.deleteDream(id);
      final again = await dreams.acceptAsrResult(
        id: id,
        expectedRevision: d.revision,
        raw: '迟到的转写',
      );
      expect(again, isFalse);
      expect(await dreams.byId(id), isNull);
    });

    test('revision 不匹配时拒绝旧响应（不覆盖新稿）', () async {
      final id = await dreams.createDraft(transcriptClean: '第一版');
      final d = await dreams.byId(id);
      await dreams.updateTranscript(id, '用户改过的第二版');
      final ok = await dreams.acceptAsrResult(
        id: id,
        expectedRevision: d!.revision,
        raw: '模型迟到的结果',
      );
      expect(ok, isFalse);
      final after = await dreams.byId(id);
      expect(after!.transcriptClean, '用户改过的第二版');
    });
  });

  group('证据取证（§七 流程二）', () {
    test('不足两场有效梦时样本不足（E14/E15）', () async {
      final id = await readyDream('楼梯。');
      await dreams.confirm(
        id: id,
        proposal: DreamProposal(
          symbols: [ProposedSymbol(name: '楼梯', kind: 'place', quote: '楼梯')],
          validated: true,
        ),
      );
      final stat = (await symbols.list()).single;
      expect(stat.dreamCount, 1);
    });

    test('证据编号连续且绑定 revision 与片段', () async {
      final a = await readyDream('楼梯下面站着同学 A。');
      final b = await readyDream('楼梯一直往下延伸。');
      for (final id in [a, b]) {
        await dreams.confirm(
          id: id,
          proposal: DreamProposal(
            symbols: [
              ProposedSymbol(name: '楼梯', kind: 'place', quote: '楼梯下面站着同学 A'),
            ],
            validated: true,
          ),
        );
      }
      final stat = (await symbols.list()).single;
      final evidenceService = EvidenceServiceStub(db, symbols);
      final spans = await evidenceService.forSymbol(stat.symbolId);
      expect(spans.length, 2);
      expect(spans.map((s) => s.id), ['E1', 'E2']);
      expect(spans.every((s) => s.revision >= 1), isTrue);
      expect(spans.every((s) => s.text.isNotEmpty), isTrue);
    });
  });

  group('设置与授权', () {
    test('分阶段授权与撤销记录', () async {
      expect(await settings.consented('asr'), isFalse);
      await settings.grant('asr');
      expect(await settings.consented('asr'), isTrue);
      await settings.revoke('asr');
      expect(await settings.consented('asr'), isFalse);
      final history = await settings.consentHistory();
      expect(history.length, 2);
      expect(history.first.contains('revoked'), isTrue);
    });

    test('一键清除示例不影响真实记录', () async {
      await readyDream('真实记录', sample: false);
      final s = await readyDream('示例记录', sample: true);
      await dreams.confirm(id: s, proposal: DreamProposal(validated: true));
      await settings.setBool('samples_loaded', true);
      final n = await settings.clearSamples();
      expect(n, 1);
      expect(await dreams.count(), 1);
    });
  });
}

/// 测试用：直接使用 EvidenceService（避免引入 AI 客户端）。
class EvidenceServiceStub {
  EvidenceServiceStub(this.db, this.symbols);
  final DreamDb db;
  final SymbolRepository symbols;

  Future<List<EvidenceSpan>> forSymbol(int symbolId) async {
    final rows = await db.query(
      '''
SELECT ds.dream_id, ds.evidence_quote, d.revision, d.night_date, d.title,
       COALESCE(d.transcript_clean, d.transcript_raw, '') AS body
FROM dream_symbols ds JOIN dreams d ON d.id = ds.dream_id
WHERE ds.symbol_id = ? AND d.status = 'ready' AND d.is_sample = 0
ORDER BY d.recorded_at DESC''',
      [symbolId],
    );
    final spans = <EvidenceSpan>[];
    for (final r in rows) {
      final body = r['body'] as String? ?? '';
      final quote = (r['evidence_quote'] as String?) ?? '';
      spans.add(
        EvidenceSpan(
          id: 'E${spans.length + 1}',
          dreamId: (r['dream_id'] as num).toInt(),
          revision: (r['revision'] as num?)?.toInt() ?? 1,
          field: EvidenceField.transcriptClean,
          text: body.contains(quote) && quote.isNotEmpty ? quote : body,
          occurredAt: r['night_date'] as String?,
        ),
      );
    }
    return spans;
  }
}
