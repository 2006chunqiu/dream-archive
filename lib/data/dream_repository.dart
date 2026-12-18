import 'dart:convert';
import 'dart:math' as math;

import '../core/models.dart';
import '../core/time.dart';
import 'db.dart';

/// 梦库数据访问（M1/M2）。
///
/// 搜索策略（§六 检索）：中文一到两字用带转义的本地包含匹配；
/// 三字及以上在 FTS5 trigram 可用时使用索引，否则统一走包含匹配。
class DreamRepository {
  DreamRepository(this.db, {this.resolveFile});
  final Future<dynamic> Function(String)? resolveFile;
  final DreamDb db;

  static const int searchLimit = 60;

  // ---------------------------------------------------------------------------
  // 查询
  // ---------------------------------------------------------------------------

  /// 列表（默认只列出真实库，示例库在“示例展示模式”里单独查询）。
  /// 共同意象按不同词条计数。只查同一档案里已归档的非示例梦。
  Future<List<Map<String, Object?>>> relatedDreams(int id) => db.query(
    '''
    SELECT d.id, d.title, d.night_date, count(DISTINCT s.name) AS score,
      group_concat(DISTINCT s.name) AS shared
    FROM dream_symbols a JOIN dream_symbols b ON a.symbol_id=b.symbol_id
    JOIN dreams original ON original.id=a.dream_id
    JOIN dreams d ON d.id=b.dream_id JOIN symbols s ON s.id=a.symbol_id
    WHERE original.id=? AND original.is_sample=0 AND original.status='ready'
      AND d.id<>original.id AND d.status='ready' AND d.is_sample=0
    GROUP BY d.id ORDER BY score DESC,d.night_date DESC,d.recorded_at DESC,d.id DESC LIMIT 3
    ''',
    [id],
  );

  Future<List<Dream>> list({
    bool includeSample = false,
    bool onlyDrafts = false,
    bool readyOnly = false,
    String? mood,
    String? fromDate,
    String? toDate,
    int limit = 400,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (!includeSample) {
      where.add("d.is_sample = 0");
    }
    if (onlyDrafts) {
      where.add("d.status <> 'ready'");
    } else if (readyOnly) {
      where.add("d.status = 'ready'");
    }
    if (mood != null && mood.isNotEmpty) {
      where.add('d.mood = ?');
      args.add(mood);
    }
    if (fromDate != null) {
      where.add('d.night_date >= ?');
      args.add(fromDate);
    }
    if (toDate != null) {
      where.add('d.night_date <= ?');
      args.add(toDate);
    }
    final sql =
        '''
SELECT d.* FROM dreams d
${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
ORDER BY d.recorded_at DESC
LIMIT $limit''';
    final rows = await db.query(sql, args);
    return rows.map(mapDream).toList();
  }

  Future<Dream?> byId(int id) async {
    final rows = await db.query('SELECT * FROM dreams WHERE id = ?', [id]);
    if (rows.isEmpty) return null;
    return mapDream(rows.first);
  }

  Future<int> count({
    bool includeSample = false,
    bool readyOnly = false,
  }) async {
    final rows = await db.query(
      'SELECT count(*) AS n FROM dreams WHERE ${includeSample ? '1=1' : 'is_sample = 0'}'
      '${readyOnly ? " AND status = 'ready'" : ''}',
    );
    return (rows.first['n'] as num).toInt();
  }

  Future<Map<String, int>> statusCounts() async {
    final rows = await db.query(
      'SELECT status, count(*) AS n FROM dreams WHERE is_sample = 0 GROUP BY status',
    );
    return {
      for (final r in rows) r['status'] as String: (r['n'] as num).toInt(),
    };
  }

  /// 关键词搜索（中文一到两字走包含匹配，三字及以上优先 FTS5 trigram）。
  Future<List<Dream>> search(
    String keyword, {
    bool includeSample = false,
    String? mood,
    String? fromDate,
    String? toDate,
    bool readyOnly = true,
  }) async {
    final kw = keyword.trim();
    if (kw.isEmpty) {
      return list(
        includeSample: includeSample,
        readyOnly: readyOnly,
        mood: mood,
        fromDate: fromDate,
        toDate: toDate,
      );
    }
    final where = <String>[];
    final args = <Object?>[];
    if (!includeSample) where.add('d.is_sample = 0');
    if (readyOnly) where.add("d.status = 'ready'");
    if (mood != null && mood.isNotEmpty) {
      where.add('d.mood = ?');
      args.add(mood);
    }
    if (fromDate != null) {
      where.add('d.night_date >= ?');
      args.add(fromDate);
    }
    if (toDate != null) {
      where.add('d.night_date <= ?');
      args.add(toDate);
    }

    final useIndex = kw.characters > 2 && db.ftsTrigramAvailable;
    final like = '?${args.length + 1}';
    args.add(_like(kw));
    final cleanMatch =
        "COALESCE(d.transcript_clean, '') LIKE $like ESCAPE '\\'";
    final bodyMatches = <String>[];
    if (useIndex) {
      final fts = '?${args.length + 1}';
      args.add(_ftsQuery(kw));
      bodyMatches.add(
        'd.id IN (SELECT rowid FROM dreams_fts WHERE dreams_fts MATCH $fts)',
      );
      if (!readyOnly) bodyMatches.add("(d.status <> 'ready' AND $cleanMatch)");
    } else {
      bodyMatches.add(cleanMatch);
    }
    where.add('''
(
  ${bodyMatches.join(' OR ')}
  OR COALESCE(d.transcript_raw, '') LIKE $like ESCAPE '\\'
  OR COALESCE(d.title, '') LIKE $like ESCAPE '\\'
  OR COALESCE(d.summary, '') LIKE $like ESCAPE '\\'
  OR d.id IN (SELECT ds.dream_id FROM dream_symbols ds
    JOIN symbols s ON s.id = ds.symbol_id
    WHERE s.normalized_name LIKE $like ESCAPE '\\' OR s.name LIKE $like ESCAPE '\\')
  OR d.id IN (SELECT dp.dream_id FROM dream_people dp
    JOIN people p ON p.id = dp.person_id
    WHERE p.alias LIKE $like ESCAPE '\\' OR p.display_name LIKE $like ESCAPE '\\')
  OR d.id IN (SELECT f.dream_id FROM followups f WHERE f.answer LIKE $like ESCAPE '\\')
)''');

    final sql =
        'SELECT d.* FROM dreams d WHERE ${where.join(' AND ')} ORDER BY d.recorded_at DESC LIMIT $searchLimit';
    final rows = await db.query(sql, args);
    return rows.map(mapDream).toList();
  }

  static String _like(String kw) =>
      '%${kw.replaceAll('\\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_')}%';

  /// FTS5 查询串：整体作为一个短语，转义双引号。
  static String _ftsQuery(String kw) => '"${kw.replaceAll('"', '""')}"';

  /// 同一意象出现在哪些梦里（来源跳转用）。
  Future<List<(Dream, String?)>> dreamsForSymbol(
    int symbolId, {
    bool includeSample = false,
  }) async {
    final rows = await db.query(
      '''
SELECT d.*, ds.evidence_quote AS quote FROM dream_symbols ds
JOIN dreams d ON d.id = ds.dream_id
WHERE ds.symbol_id = ? ${includeSample ? '' : 'AND d.is_sample = 0'}
ORDER BY d.recorded_at DESC''',
      [symbolId],
    );
    return rows.map((r) => (mapDream(r), r['quote'] as String?)).toList();
  }

  // ---------------------------------------------------------------------------
  // 写入：草稿与状态机
  // ---------------------------------------------------------------------------

  Future<int> createDraft({
    String? transcriptRaw,
    String? transcriptClean,
    String? audioPath,
    int audioDurationMs = 0,
    DreamStatus status = DreamStatus.localDraft,
    String wakeMode = 'text',
    bool isSample = false,
    String? title,
    Dream? replace,
  }) async {
    final now = DreamTime.nowIso();
    final night = replace?.nightDate ?? DreamTime.todayKey();
    final sql = replace == null
        ? '''
INSERT INTO dreams (night_date, recorded_at, audio_path, audio_duration_ms, transcript_raw,
  transcript_clean, title, wake_mode, status, is_sample, scope, revision, created_at, updated_at)
VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?) RETURNING id'''
        : '''
UPDATE dreams SET audio_path = ?, audio_duration_ms = ?, transcript_raw = ?,
  transcript_clean = ?, title = ?, status = ?, job_json = NULL, proposal_json = NULL,
  low_confidence_json = NULL, revision = revision + 1, updated_at = ?
WHERE id = ?''';
    if (replace == null) {
      final rows = await db.query(sql, [
        night,
        now,
        audioPath,
        audioDurationMs,
        transcriptRaw,
        transcriptClean,
        title,
        wakeMode,
        status.code,
        isSample ? 1 : 0,
        isSample ? 'sample' : 'personal',
        now,
        now,
      ]);
      return (rows.single['id'] as num).toInt();
    }
    await db.run(sql, [
      audioPath ?? replace.audioPath,
      audioDurationMs > 0 ? audioDurationMs : replace.audioDurationMs,
      transcriptRaw ?? replace.transcriptRaw,
      transcriptClean ?? replace.transcriptClean,
      title ?? replace.title,
      status.code,
      now,
      replace.id,
    ]);
    return replace.id;
  }

  /// 仅记录录音文件（先落盘再关联草稿：requirement §六 状态与重试）。
  Future<int> createRecordingDraft({
    required String audioPath,
    required int durationMs,
    Dream? replace,
  }) => createDraft(
    audioPath: audioPath,
    audioDurationMs: durationMs,
    status: DreamStatus.localDraft,
    wakeMode: 'voice',
    replace: replace,
  );

  /// 更新校对文本；revision 自增，用于拒收旧响应。
  Future<int> updateTranscript(int id, String clean, {String? raw}) async {
    await db.run(
      '''
UPDATE dreams SET transcript_clean = ?, ${raw != null ? 'transcript_raw = ?,' : ''}
  status = CASE WHEN status IN ('pending_asr', 'pending_ai') THEN 'review' ELSE status END,
  job_json = NULL, proposal_json = NULL, low_confidence_json = NULL,
  revision = revision + 1, updated_at = ? WHERE id = ?''',
      [clean, ?raw, DreamTime.nowIso(), id],
    );
    final d = await byId(id);
    return d?.revision ?? 0;
  }

  /// 任务状态与提案一并保存。旧版本或已入库的梦拒收后台写回。
  Future<bool> setJobState(
    Dream snapshot,
    DreamStatus status, {
    DreamJob? job,
    DreamProposal? proposal,
  }) async =>
      await db.update(
        '''
UPDATE dreams SET status = ?, job_json = ?, proposal_json = COALESCE(?, proposal_json), updated_at = ?
WHERE id = ? AND revision = ? AND status <> 'ready'
''',
        [
          status.code,
          job?.toJsonString(),
          proposal == null ? null : jsonEncode(proposal.toJson()),
          DreamTime.nowIso(),
          snapshot.id,
          snapshot.revision,
        ],
      ) ==
      1;

  Future<Dream?> saveDraftForExtraction(Dream snapshot, String text) async {
    final rows = await db.query(
      '''
UPDATE dreams SET transcript_clean = ?, status = 'pending_ai',
  revision = revision + 1, proposal_json = NULL, job_json = NULL, updated_at = ?
WHERE id = ? AND revision = ? AND status <> 'ready'
RETURNING *
''',
      [text, DreamTime.nowIso(), snapshot.id, snapshot.revision],
    );
    return rows.isEmpty ? null : mapDream(rows.single);
  }

  /// 拒绝过期写回（revision 不匹配）：返回 false 表示该响应应丢弃。
  Future<bool> acceptAsrResult({
    required int id,
    required int expectedRevision,
    required String raw,
    String? clean,
    List<LowConfSpan> spans = const [],
  }) async {
    return db.transaction(() async {
      final rows = await db.query(
        "SELECT revision FROM dreams WHERE id = ? AND status <> 'ready'",
        [id],
      );
      if (rows.isEmpty) return false; // 已删除：不复活
      final rev = (rows.first['revision'] as num).toInt();
      if (rev != expectedRevision) return false; // 旧响应：不覆盖新稿
      final useClean = clean == null || clean.trim().isEmpty;
      await db.run(
        '''
UPDATE dreams SET transcript_raw = ?, transcript_clean = ?, low_confidence_json = ?,
  status = ?, job_json = NULL, proposal_json = NULL, updated_at = ? WHERE id = ?''',
        [
          raw,
          useClean ? raw : clean,
          spans.isEmpty
              ? null
              : jsonEncode(spans.map((s) => s.toJson()).toList()),
          DreamStatus.review.code,
          DreamTime.nowIso(),
          id,
        ],
      );
      return true;
    });
  }

  Future<void> setTitle(int id, String? title) async {
    await db.run('UPDATE dreams SET title = ?, updated_at = ? WHERE id = ?', [
      title,
      DreamTime.nowIso(),
      id,
    ]);
  }

  /// 用户在 review 确认后，一个事务内写入结构化信息、关联表和索引，状态转为 ready。
  Future<void> confirm({
    required int id,
    required DreamProposal proposal,
  }) async {
    await db.transaction(() async {
      final now = DreamTime.nowIso();
      final current = await byId(id);
      if (current == null) throw StateError('dream not found');
      final revision = current.revision;
      await db.run(
        '''
UPDATE dreams SET title = ?, summary = ?, mood = ?, mood_intensity = ?,
  is_interrupted = ?, status = 'ready', proposal_json = ?, updated_at = ?
WHERE id = ?''',
        [
          proposal.title,
          proposal.summary,
          proposal.mood,
          proposal.moodIntensity,
          (proposal.isInterrupted ?? current.isInterrupted) ? 1 : 0,
          jsonEncode(proposal.toJson()),
          now,
          id,
        ],
      );
      // 关联表整表重写（确认即视为用户认可的最终集合）
      await _replaceSymbols(id, proposal.symbols);
      await _replacePeople(id, proposal.people);
      await _reindex(id, revision);
    });
  }

  Future<void> _replaceSymbols(
    int dreamId,
    List<ProposedSymbol> symbols,
  ) async {
    await db.run('DELETE FROM dream_symbols WHERE dream_id = ?', [dreamId]);
    final seen = <String>{};
    for (final s in symbols) {
      final name = s.name.trim();
      if (name.isEmpty) continue;
      final norm = normalizeSymbol(name);
      if (!seen.add('$norm|${s.kind}')) continue;
      final symbolId = await _ensureSymbol(name, norm, s.kind);
      await db.run(
        'INSERT OR REPLACE INTO dream_symbols(dream_id, symbol_id, evidence_quote, salience) VALUES (?, ?, ?, 1)',
        [dreamId, symbolId, s.quote],
      );
    }
    await db.run(
      'DELETE FROM symbols WHERE id NOT IN '
      '(SELECT DISTINCT symbol_id FROM dream_symbols) AND id NOT IN '
      '(SELECT DISTINCT symbol_id FROM interpretations WHERE symbol_id IS NOT NULL)',
    );
  }

  Future<int> _ensureSymbol(String name, String norm, String kind) async {
    final rows = await db.query(
      'SELECT id FROM symbols WHERE normalized_name = ? AND kind = ?',
      [norm, SymbolKind.fromCode(kind).code],
    );
    if (rows.isNotEmpty) return (rows.first['id'] as num).toInt();
    await db.run(
      'INSERT INTO symbols(name, normalized_name, kind, created_at) VALUES (?, ?, ?, ?)',
      [name, norm, SymbolKind.fromCode(kind).code, DreamTime.nowIso()],
    );
    final idRow = await db.query('SELECT last_insert_rowid() AS id');
    return (idRow.first['id'] as num).toInt();
  }

  Future<void> _replacePeople(int dreamId, List<ProposedPerson> people) async {
    await db.run('DELETE FROM dream_people WHERE dream_id = ?', [dreamId]);
    final seen = <String>{};
    for (final p in people) {
      final alias = p.alias.trim();
      if (alias.isEmpty) continue;
      final norm = normalizeSymbol(alias);
      if (!seen.add(norm)) continue;
      final rows = await db.query('SELECT id FROM people WHERE alias = ?', [
        alias,
      ]);
      int personId;
      if (rows.isNotEmpty) {
        personId = (rows.first['id'] as num).toInt();
      } else {
        await db.run('INSERT INTO people(alias, created_at) VALUES (?, ?)', [
          alias,
          DreamTime.nowIso(),
        ]);
        personId =
            ((await db.query('SELECT last_insert_rowid() AS id')).first['id']
                    as num)
                .toInt();
      }
      await db.run(
        'INSERT OR REPLACE INTO dream_people(dream_id, person_id, role, persona) VALUES (?, ?, NULL, ?)',
        [dreamId, personId, p.quote],
      );
    }
  }

  /// 重建词条索引（规范名变更后 / 编辑后调用）。
  Future<void> _reindex(int dreamId, int revision) async {
    // 文档中的“索引”即 dream_symbols / people 关联表与搜索虚表；
    // 三字及以上查询依赖 dreams_fts，这里同步虚表内容。
    if (db.ftsTrigramAvailable) {
      final d = await byId(dreamId);
      await db.run('DELETE FROM dreams_fts WHERE rowid = ?', [dreamId]);
      if (d != null && d.status == DreamStatus.ready) {
        await db.run(
          'INSERT INTO dreams_fts(rowid, title, body) VALUES (?, ?, ?)',
          [dreamId, d.title ?? '', d.text],
        );
      }
    }
    // revision 变化时，依赖旧 revision 的观察标记失效（§六 编辑使旧观察失效）
    final stale = await db.query(
      "SELECT id FROM interpretations WHERE dream_id = ? AND safety_flag = 'ok'",
      [dreamId],
    );
    for (final row in stale) {
      final id = (row['id'] as num).toInt();
      final ev = await db.query(
        'SELECT evidence_json FROM interpretations WHERE id = ?',
        [id],
      );
      final raw = ev.first['evidence_json'] as String? ?? '[]';
      if (_evidenceMatchesRevision(raw, revision)) continue;
      await db.run(
        "UPDATE interpretations SET safety_flag = 'stale' WHERE id = ?",
        [id],
      );
    }
  }

  /// 判断证据是否仍然指向当前修订。
  ///
  /// 逐个解析 evidence_json 中的 revision 字段；只要能解析出数值就比较，
  /// 避免依赖字符串格式（"revision":3 与 "revision": 3 都要能识别）。
  static bool _evidenceMatchesRevision(String raw, int revision) {
    if (raw.trim().isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      final items = decoded is List ? decoded : <dynamic>[decoded];
      for (final item in items) {
        if (item is Map && item['revision'] is num) {
          if ((item['revision'] as num).toInt() == revision) return true;
        }
      }
      return false;
    } catch (_) {
      // 解析失败时退回宽松的文本判断
      return raw.contains('"revision":$revision');
    }
  }

  /// 编辑文本（保存修订）。返回新的 revision。
  Future<int> updateContent({
    required int id,
    required String clean,
    String? title,
    String? summary,
    String? mood,
    int? moodIntensity,
    bool? isInterrupted,
    List<ProposedSymbol>? symbols,
    List<ProposedPerson>? people,
  }) async {
    return db.transaction(() async {
      final now = DreamTime.nowIso();
      await db.run(
        '''
UPDATE dreams SET transcript_clean = ?, title = COALESCE(?, title), summary = ?,
  mood = ?, mood_intensity = ?, is_interrupted = ?, revision = revision + 1, updated_at = ?
WHERE id = ?''',
        [
          clean,
          title,
          summary,
          mood,
          moodIntensity,
          (isInterrupted ?? false) ? 1 : 0,
          now,
          id,
        ],
      );
      if (symbols != null) await _replaceSymbols(id, symbols);
      if (people != null) await _replacePeople(id, people);
      final d = await byId(id);
      await _reindex(id, d?.revision ?? 0);
      return d?.revision ?? 0;
    });
  }

  // ---------------------------------------------------------------------------
  // 删除
  // ---------------------------------------------------------------------------

  /// 删除：先隐藏记录（status=recording 视作已隐藏占位），再事务删除数据库、
  /// 索引、引用与派生创作；文件进入持久清理清单（docs/heavy — 文件失败补偿）。
  Future<List<String>> deleteDream(int id, {bool keepCreations = false}) async {
    final files = <String>[];
    await db.transaction(() async {
      final d = await byId(id);
      if (d == null) return;
      if (d.audioPath != null) files.add(d.audioPath!);
      if (!keepCreations) {
        final creations = await db.query(
          'SELECT image_path FROM creations WHERE dream_id = ?',
          [id],
        );
        for (final c in creations) {
          final img = c['image_path'] as String?;
          if (img != null) files.add(img);
        }
        await db.run('DELETE FROM creations WHERE dream_id = ?', [id]);
      } else {
        // 保留创作：解除源关联，副本仍可能包含原文（需向用户确认）
        await db.run(
          'UPDATE creations SET dream_id = NULL WHERE dream_id = ?',
          [id],
        );
      }
      await db.run('DELETE FROM interpretations WHERE dream_id = ?', [id]);
      await db.run('DELETE FROM followups WHERE dream_id = ?', [id]);
      await db.run('DELETE FROM dream_symbols WHERE dream_id = ?', [id]);
      await db.run('DELETE FROM dream_people WHERE dream_id = ?', [id]);
      if (db.ftsTrigramAvailable) {
        await db.run('DELETE FROM dreams_fts WHERE rowid = ?', [id]);
      }
      await db.run('DELETE FROM dreams WHERE id = ?', [id]);
      await db.run(
        'DELETE FROM symbols WHERE id NOT IN '
        '(SELECT DISTINCT symbol_id FROM dream_symbols)',
      );
      await db.run(
        'DELETE FROM people WHERE id NOT IN '
        '(SELECT DISTINCT person_id FROM dream_people)',
      );
      for (final f in files) {
        await db.run(
          'INSERT OR IGNORE INTO app_settings(key, value) VALUES (?, ?)',
          ['pending_cleanup_$f', f],
        );
      }
    });
    return files;
  }

  /// 启动时补偿未能删除的文件（清理清单）。
  Future<int> drainCleanupQueue(String Function(String path) resolve) async {
    final rows = await db.query(
      "SELECT key, value FROM app_settings WHERE key LIKE 'pending_cleanup_%'",
    );
    var removed = 0;
    for (final r in rows) {
      final key = r['key'] as String;
      final path = r['value'] as String;
      try {
        final file = await _fileOf(resolve(path));
        if (file == null) continue;
        if (await file.exists()) {
          await file.delete();
          removed++;
        }
        await db.run('DELETE FROM app_settings WHERE key = ?', [key]);
      } catch (_) {
        // 短暂的文件占用会在下次启动时重试，保留清理任务。
      }
    }
    return removed;
  }

  // 注入式文件删除，避免仓库层直接依赖 dart:io 的路径解析细节。
  static Future<dynamic> Function(String)? fileResolver;

  Future<dynamic> _fileOf(String path) async =>
      await (resolveFile ?? fileResolver)?.call(path);

  // ---------------------------------------------------------------------------
  // 映射
  // ---------------------------------------------------------------------------

  static Dream mapDream(Map<String, Object?> r) => Dream(
    id: (r['id'] as num).toInt(),
    nightDate: r['night_date'] as String,
    recordedAt: r['recorded_at'] as String,
    audioPath: r['audio_path'] as String?,
    audioDurationMs: (r['audio_duration_ms'] as num?)?.toInt() ?? 0,
    transcriptRaw: r['transcript_raw'] as String?,
    transcriptClean: r['transcript_clean'] as String?,
    lowConfidenceJson: r['low_confidence_json'] as String?,
    title: r['title'] as String?,
    summary: r['summary'] as String?,
    mood: r['mood'] as String?,
    moodIntensity: (r['mood_intensity'] as num?)?.toInt(),
    isLucid: (r['is_lucid'] as num?) == 1,
    isNightmare: (r['is_nightmare'] as num?) == 1,
    isInterrupted: (r['is_interrupted'] as num?) == 1,
    wakeMode: (r['wake_mode'] as String?) ?? 'voice',
    seriesId: (r['series_id'] as num?)?.toInt(),
    status: DreamStatus.fromCode(r['status'] as String?),
    isSample: (r['is_sample'] as num?) == 1 || r['scope'] == 'sample',
    revision: (r['revision'] as num?)?.toInt() ?? 1,
    proposalJson: r['proposal_json'] as String?,
    jobJson: r['job_json'] as String?,
    createdAt: r['created_at'] as String?,
    updatedAt: r['updated_at'] as String?,
  );

  static String normalizeSymbol(String name) {
    var n = name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    for (final suffix in const ['的', '了', '着', '过', '们']) {
      if (n.length > 1 && n.endsWith(suffix)) n = n.substring(0, n.length - 1);
    }
    return n;
  }
}

extension on String {
  int get characters => runes.length;
}

/// 编辑相似度：用于“相似梦”（F2.4，P1 简化实现）——本地字符 n-gram 余弦。
double textSimilarity(String a, String b) {
  final ga = _grams(a);
  final gb = _grams(b);
  if (ga.isEmpty || gb.isEmpty) return 0;
  var inter = 0;
  final small = ga.length < gb.length ? ga : gb;
  final big = identical(small, ga) ? gb : ga;
  for (final g in small) {
    if (big.contains(g)) inter++;
  }
  return inter / math.sqrt(ga.length * gb.length);
}

Set<String> _grams(String s) {
  final clean = s.replaceAll(RegExp(r'\s+'), '');
  final out = <String>{};
  for (var i = 0; i + 1 < clean.length; i++) {
    out.add(clean.substring(i, i + 2));
  }
  return out;
}
