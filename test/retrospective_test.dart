import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:dream_archive/core/models.dart';
import 'package:dream_archive/data/db.dart';
import 'package:dream_archive/data/dream_repository.dart';
import 'package:dream_archive/data/night_review.dart';
import 'package:dream_archive/ai/weekly_agent.dart';
import 'package:dream_archive/ui/create/retrospective.dart';

void main() {
  Dream d(
    int id,
    String date, {
    bool sample = false,
    DreamStatus status = DreamStatus.ready,
  }) => Dream(
    id: id,
    nightDate: date,
    recordedAt: date,
    status: status,
    isSample: sample,
    transcriptClean: '私有原梦',
  );
  final review = NightReview(
    [for (int i = 1; i <= 7; i++) '2026-01-0$i'],
    [d(1, '2026-01-01'), d(2, '2026-01-02')],
    {
      '私有意象': {1, 2},
    },
    {'2026-01-01': '个人打点'},
  );
  test('年度按夜去重，排除草稿、示例和其他年', () {
    final y = YearSummary('2026', [
      ...review.dreams,
      d(3, '2026-01-02'),
      d(4, '2025-01-01'),
      d(5, '2026-03-01', sample: true),
      d(6, '2026-04-01', status: DreamStatus.review),
    ]);
    expect(y.nights.length, 2);
    expect(y.months.first, 3);
    expect(y.count, 3);
  });
  test('周报只允许模型读取汇总，工具最多四次', () async {
    final a = WeeklyAgent(review);
    await a.run((q) async {
      expect(q, isNot(contains(RegExp('私有|个人|2026'))));
      return jsonEncode({'tool': (jsonDecode(q)['available'] as List).first});
    }, () => true);
    expect(a.steps, ['rhythm', 'moods', 'repeat', 'finish']);
    expect(a.facts.length, 3);
    expect(a.reason, '周报已生成');
  });
  test('周报拒绝越权、提前结束、工具重复或已取消的响应', () async {
    for (final k in ['delete', 'finish', 'rhythm']) {
      final a = WeeklyAgent(review);
      await a.run((q) async => jsonEncode({'tool': k}), () => true);
      expect(a.reason, '工具请求无效');
    }
    final a = WeeklyAgent(review);
    var active = true;
    await a.run((q) async {
      active = false;
      return '{"tool":"rhythm"}';
    }, () => active);
    expect(a.steps, isEmpty);
    expect(a.reason, '已取消');
  });
  test('相似梦按共同意象排序，排除本梦、示例和未入库梦，上限三条', () async {
    final db = await DreamDb.openMemory();
    addTearDown(db.close);
    final repo = DreamRepository(db);
    for (final name in ['月台', '列车']) {
      await db.run(
        "INSERT INTO symbols (name,normalized_name,created_at) VALUES(?,?,'2026-12-18')",
        [name, name],
      );
    }
    for (int i = 0; i < 7; i++) {
      final id = await repo.createDraft(
        title: '梦$i',
        isSample: i == 5,
        status: i == 6 ? DreamStatus.localDraft : DreamStatus.ready,
      );
      await db.run(
        'INSERT INTO dream_symbols(dream_id,symbol_id) VALUES(?,1)',
        [id],
      );
      if (i <= 1 || i > 4)
        await db.run(
          'INSERT INTO dream_symbols(dream_id,symbol_id) VALUES(?,2)',
          [id],
        );
    }
    final matches = await repo.relatedDreams(1);
    expect(matches.length, 3);
    expect(matches.first['score'], 2);
    expect(matches.first['id'], 2);
    expect(await repo.relatedDreams(6), isEmpty);
  });
}
