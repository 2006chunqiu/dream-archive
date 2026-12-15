import 'dart:convert';

import '../core/models.dart';
import '../core/time.dart';
import 'db.dart';
import 'dream_repository.dart';

/// 意象词条（M3 个人象征词典，F3.1）
///
/// 所有统计数字都由 SQL 即时计算后交给代码填充，模型只看到编号后的片段。
class SymbolRepository {
  SymbolRepository(this.db, this.dreams);
  final DreamDb db;
  final DreamRepository dreams;

  /// 词条列表：出现次数、跨度、常见情绪。默认排除示例与未确认草稿。
  Future<List<SymbolStat>> list({bool includeSample = false}) async {
    final total = await dreams.count(
      includeSample: includeSample,
      readyOnly: true,
    );
    final rows = await db.query('''
SELECT s.id, s.name, s.kind, count(d.id) AS n,
       min(d.night_date) AS first_seen, max(d.night_date) AS last_seen
FROM symbols s
JOIN dream_symbols ds ON ds.symbol_id = s.id
JOIN dreams d ON d.id = ds.dream_id
WHERE d.status = 'ready' ${includeSample ? '' : 'AND d.is_sample = 0'}
GROUP BY s.id
ORDER BY n DESC, s.name ASC''');
    final result = <SymbolStat>[];
    for (final r in rows) {
      final id = (r['id'] as num).toInt();
      final moods = await db.query(
        '''
SELECT d.mood AS mood, count(*) AS n FROM dream_symbols ds
JOIN dreams d ON d.id = ds.dream_id
WHERE ds.symbol_id = ? AND d.status = 'ready' AND d.mood IS NOT NULL
  ${includeSample ? '' : 'AND d.is_sample = 0'}
GROUP BY d.mood ORDER BY n DESC''',
        [id],
      );
      result.add(
        SymbolStat(
          symbolId: id,
          name: r['name'] as String,
          kind: r['kind'] as String,
          dreamCount: (r['n'] as num).toInt(),
          totalDreams: total,
          firstSeen: r['first_seen'] as String?,
          lastSeen: r['last_seen'] as String?,
          moodCounts: {
            for (final m in moods) m['mood'] as String: (m['n'] as num).toInt(),
          },
        ),
      );
    }
    return result;
  }

  Future<SymbolStat?> byId(int symbolId, {bool includeSample = false}) async {
    final all = await list(includeSample: includeSample);
    for (final s in all) {
      if (s.symbolId == symbolId) return s;
    }
    return null;
  }

  /// 最近 N 天的出现场次（“最近 30 天”）。
  Future<int> countWithin(
    int symbolId,
    int days, {
    bool includeSample = false,
  }) async {
    final since = DreamTime.dateKey(
      DateTime.now().subtract(Duration(days: days)),
    );
    final rows = await db.query(
      '''
SELECT count(*) AS n FROM dream_symbols ds JOIN dreams d ON d.id = ds.dream_id
WHERE ds.symbol_id = ? AND d.status = 'ready' AND d.night_date >= ?
  ${includeSample ? '' : 'AND d.is_sample = 0'}''',
      [symbolId, since],
    );
    return (rows.first['n'] as num).toInt();
  }

  Future<void> toggleDreamSign(int symbolId, bool isSign) async {
    await db.run('UPDATE symbols SET is_dream_sign = ? WHERE id = ?', [
      isSign ? 1 : 0,
      symbolId,
    ]);
  }

  /// 更新规范名后重建索引（§六 symbols 约束）。
  Future<void> rename(int symbolId, String newName) async {
    final norm = DreamRepository.normalizeSymbol(newName);
    await db.transaction(() async {
      final clash = await db.query(
        'SELECT id FROM symbols WHERE normalized_name = ? AND id <> ?',
        [norm, symbolId],
      );
      if (clash.isNotEmpty) {
        // 合并到已有词条：转移关联后删除本词条。
        final target = (clash.first['id'] as num).toInt();
        await db.run(
          'INSERT OR IGNORE INTO dream_symbols(dream_id, symbol_id, evidence_quote, salience) '
          'SELECT dream_id, ?, evidence_quote, salience FROM dream_symbols WHERE symbol_id = ?',
          [target, symbolId],
        );
        await db.run('DELETE FROM dream_symbols WHERE symbol_id = ?', [
          symbolId,
        ]);
        await db.run(
          'UPDATE interpretations SET symbol_id = ? WHERE symbol_id = ?',
          [target, symbolId],
        );
        await db.run('DELETE FROM symbols WHERE id = ?', [symbolId]);
      } else {
        await db.run(
          'UPDATE symbols SET name = ?, normalized_name = ? WHERE id = ?',
          [newName.trim(), norm, symbolId],
        );
      }
    });
  }

  /// 意象共现（F2.5 图谱的简化：共现列表）。
  Future<List<({int otherId, String name, int count})>> cooccurrence(
    int symbolId,
  ) async {
    final rows = await db.query(
      '''
SELECT s2.id AS other_id, s2.name AS name, count(*) AS n
FROM dream_symbols a
JOIN dream_symbols b ON b.dream_id = a.dream_id AND b.symbol_id <> a.symbol_id
JOIN symbols s2 ON s2.id = b.symbol_id
JOIN dreams d ON d.id = a.dream_id
WHERE a.symbol_id = ? AND d.status = 'ready' AND d.is_sample = 0
GROUP BY s2.id ORDER BY n DESC, name ASC LIMIT 12''',
      [symbolId],
    );
    return rows
        .map(
          (r) => (
            otherId: (r['other_id'] as num).toInt(),
            name: r['name'] as String,
            count: (r['n'] as num).toInt(),
          ),
        )
        .toList();
  }

  /// 人物表（F2.5）：代号与出场次数。
  Future<
    List<
      ({int id, String alias, String? displayName, String? relation, int count})
    >
  >
  people() async {
    final rows = await db.query('''
SELECT p.id, p.alias, p.display_name, p.relation, count(dp.dream_id) AS n
FROM people p JOIN dream_people dp ON dp.person_id = p.id
JOIN dreams d ON d.id = dp.dream_id
WHERE d.status = 'ready' AND d.is_sample = 0
GROUP BY p.id ORDER BY n DESC, p.alias ASC''');
    return rows
        .map(
          (r) => (
            id: (r['id'] as num).toInt(),
            alias: r['alias'] as String,
            displayName: r['display_name'] as String?,
            relation: r['relation'] as String?,
            count: (r['n'] as num).toInt(),
          ),
        )
        .toList();
  }

  Future<List<Dream>> dreamsForPerson(int personId) async {
    final rows = await db.query(
      '''
SELECT d.* FROM dream_people dp JOIN dreams d ON d.id = dp.dream_id
WHERE dp.person_id = ? AND d.is_sample = 0 ORDER BY d.recorded_at DESC''',
      [personId],
    );
    return rows.map(DreamRepository.mapDream).toList();
  }

  Future<void> setPersonDisplay(
    int personId,
    String? display,
    String? relation,
  ) async {
    await db.run(
      'UPDATE people SET display_name = ?, relation = ? WHERE id = ?',
      [display, relation, personId],
    );
  }

  /// 一场梦的意象关联。
  Future<List<DreamSymbolLink>> symbolsOfDream(int dreamId) async {
    final rows = await db.query(
      '''
SELECT ds.symbol_id, ds.evidence_quote, ds.salience, s.name, s.kind, s.is_dream_sign
FROM dream_symbols ds JOIN symbols s ON s.id = ds.symbol_id
WHERE ds.dream_id = ? ORDER BY s.name''',
      [dreamId],
    );
    return rows
        .map(
          (r) => DreamSymbolLink(
            symbolId: (r['symbol_id'] as num).toInt(),
            name: r['name'] as String,
            kind: r['kind'] as String,
            evidenceQuote: r['evidence_quote'] as String?,
            salience: (r['salience'] as num?)?.toInt() ?? 1,
            isDreamSign: (r['is_dream_sign'] as num?) == 1,
          ),
        )
        .toList();
  }

  Future<List<PersonLink>> peopleOfDream(int dreamId) async {
    final rows = await db.query(
      '''
SELECT p.id, p.alias, p.display_name, p.relation, dp.role, dp.persona
FROM dream_people dp JOIN people p ON p.id = dp.person_id
WHERE dp.dream_id = ? ORDER BY p.alias''',
      [dreamId],
    );
    return rows
        .map(
          (r) => PersonLink(
            personId: (r['id'] as num).toInt(),
            alias: r['alias'] as String,
            displayName: r['display_name'] as String?,
            relation: r['relation'] as String?,
            role: r['role'] as String?,
            persona: r['persona'] as String?,
          ),
        )
        .toList();
  }

  // ---------------------------------------------------------------------------
  // 统计（F2.6）
  // ---------------------------------------------------------------------------

  Future<DreamStatSnapshot> stats({String? fromDate, String? toDate}) async {
    final where = ["d.is_sample = 0", "d.status = 'ready'"];
    final args = <Object?>[];
    if (fromDate != null) {
      where.add('d.night_date >= ?');
      args.add(fromDate);
    }
    if (toDate != null) {
      where.add('d.night_date <= ?');
      args.add(toDate);
    }
    final w = where.join(' AND ');
    final base = await db.query(
      'SELECT count(*) AS n, min(d.night_date) AS from_d, max(d.night_date) AS to_d, '
      'sum(d.is_lucid) AS lucid, sum(d.is_nightmare) AS nightmare '
      'FROM dreams d WHERE $w',
      args,
    );
    final moods = await db.query(
      'SELECT d.mood AS mood, count(*) AS n FROM dreams d WHERE $w AND d.mood IS NOT NULL '
      'GROUP BY d.mood ORDER BY n DESC',
      args,
    );
    final symbols = await db.query('''
SELECT s.name AS name, count(*) AS n FROM dream_symbols ds
JOIN dreams d ON d.id = ds.dream_id JOIN symbols s ON s.id = ds.symbol_id
WHERE $w
GROUP BY s.id ORDER BY n DESC LIMIT 12''', args);
    return DreamStatSnapshot(
      dreamCount: (base.first['n'] as num).toInt(),
      fromDate: base.first['from_d'] as String?,
      toDate: base.first['to_d'] as String?,
      moodCounts: {
        for (final r in moods) r['mood'] as String: (r['n'] as num).toInt(),
      },
      symbolCounts: [
        for (final r in symbols)
          MapEntry(r['name'] as String, (r['n'] as num).toInt()),
      ],
      lucidCount: (base.first['lucid'] as num?)?.toInt() ?? 0,
      nightmareCount: (base.first['nightmare'] as num?)?.toInt() ?? 0,
    );
  }

  // ---------------------------------------------------------------------------
  // 观察（interpretations）
  // ---------------------------------------------------------------------------

  Future<int> saveInterpretation({
    int? dreamId,
    int? symbolId,
    required ObservationLens lens,
    required String content,
    required List<EvidenceSpan> evidence,
    String safetyFlag = 'ok',
  }) async {
    await db.run(
      '''
INSERT INTO interpretations(dream_id, symbol_id, lens, content, evidence_json, safety_flag, created_at)
VALUES (?, ?, ?, ?, ?, ?, ?)''',
      [
        dreamId,
        symbolId,
        lens.code,
        content,
        _evidenceJson(evidence),
        safetyFlag,
        DreamTime.nowIso(),
      ],
    );
    final r = await db.query('SELECT last_insert_rowid() AS id');
    return (r.first['id'] as num).toInt();
  }

  Future<void> setResonance(int id, String? resonance) async {
    await db.run('UPDATE interpretations SET resonance = ? WHERE id = ?', [
      resonance,
      id,
    ]);
  }

  Future<void> setUserNote(int id, String? note) async {
    await db.run('UPDATE interpretations SET user_note = ? WHERE id = ?', [
      note,
      id,
    ]);
  }

  Future<void> deleteInterpretation(int id) async {
    await db.run('DELETE FROM interpretations WHERE id = ?', [id]);
  }

  Future<List<Interpretation>> interpretationsForSymbol(int symbolId) async {
    final rows = await db.query(
      'SELECT * FROM interpretations WHERE symbol_id = ? ORDER BY created_at DESC',
      [symbolId],
    );
    return rows.map(_mapInterp).toList();
  }

  Future<List<Interpretation>> interpretationsForDream(int dreamId) async {
    final rows = await db.query(
      'SELECT * FROM interpretations WHERE dream_id = ? ORDER BY created_at DESC',
      [dreamId],
    );
    return rows.map(_mapInterp).toList();
  }

  /// 反问式解梦的自填理解（F3.3：用户自填内容可编辑或删除）。
  Future<int> saveReflectionQuestion(int dreamId, String question) async {
    return saveInterpretation(
      dreamId: dreamId,
      lens: ObservationLens.narrative,
      content: question,
      evidence: const [],
      safetyFlag: 'question',
    );
  }

  String _evidenceJson(List<EvidenceSpan> evidence) =>
      jsonEncode(evidence.map((e) => e.toJson()).toList());

  Interpretation _mapInterp(Map<String, Object?> r) => Interpretation(
    id: (r['id'] as num).toInt(),
    dreamId: (r['dream_id'] as num?)?.toInt() ?? 0,
    symbolId: (r['symbol_id'] as num?)?.toInt(),
    lens: (r['lens'] as String?) ?? 'personal',
    content: r['content'] as String,
    evidenceJson: (r['evidence_json'] as String?) ?? '[]',
    resonance: r['resonance'] as String?,
    userNote: r['user_note'] as String?,
    safetyFlag: (r['safety_flag'] as String?) ?? 'ok',
    createdAt: (r['created_at'] as String?) ?? '',
  );
}
