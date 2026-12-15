import 'dart:convert';

import '../core/models.dart';
import '../core/time.dart';
import 'db.dart';
import 'dream_repository.dart';

/// 追问、睡前打点、创作、分享记录、提醒、运行记录（M1/M4/M5/M6/M7）
class MiscRepository {
  MiscRepository(this.db);
  final DreamDb db;

  // ---- 追问（F1.5）----
  Future<List<Followup>> followupsFor(int dreamId) async {
    final rows = await db.query(
      'SELECT * FROM followups WHERE dream_id = ? ORDER BY id',
      [dreamId],
    );
    return rows
        .map(
          (r) => Followup(
            id: (r['id'] as num).toInt(),
            dreamId: (r['dream_id'] as num).toInt(),
            question: r['question'] as String,
            answer: r['answer'] as String?,
            skipped: (r['skipped'] as num?) == 1,
            askedAt: r['asked_at'] as String,
          ),
        )
        .toList();
  }

  Future<int> addFollowup({
    required int dreamId,
    required String question,
    String? answer,
    bool skipped = false,
  }) async {
    await db.run(
      'INSERT INTO followups(dream_id, question, answer, skipped, asked_at) VALUES (?, ?, ?, ?, ?)',
      [dreamId, question, answer, skipped ? 1 : 0, DreamTime.nowIso()],
    );
    final r = await db.query('SELECT last_insert_rowid() AS id');
    return (r.first['id'] as num).toInt();
  }

  Future<void> answerFollowup(int id, String answer) async {
    await db.run('UPDATE followups SET answer = ?, skipped = 0 WHERE id = ?', [
      answer.trim(),
      id,
    ]);
  }

  Future<void> completeFollowups(int dreamId) async {
    // 追问答案另存并可追溯：答案已保存在 followups，这里无需额外写入。
  }

  // ---- 睡前打点（F1.6，P1）----
  Future<PreSleepLog?> preSleep(String dateKey) async {
    final rows = await db.query(
      'SELECT * FROM pre_sleep_logs WHERE log_date = ?',
      [dateKey],
    );
    if (rows.isEmpty) return null;
    return mapPreSleep(rows.first);
  }

  Future<List<PreSleepLog>> recentPreSleep({int limit = 30}) async {
    final rows = await db.query(
      'SELECT * FROM pre_sleep_logs ORDER BY log_date DESC LIMIT ?',
      [limit],
    );
    return rows.map(mapPreSleep).toList();
  }

  static PreSleepLog mapPreSleep(Map<String, Object?> r) => PreSleepLog(
    id: (r['id'] as num).toInt(),
    logDate: r['log_date'] as String,
    dayResidue: r['day_residue'] as String?,
    caffeine: r['caffeine'] as String?,
    exercise: r['exercise'] as String?,
    stress: (r['stress'] as num?)?.toInt(),
    incubationGoal: r['incubation_goal'] as String?,
    morningSleepQuality: (r['morning_sleep_quality'] as num?)?.toInt(),
    highlight: r['highlight'] as String?,
    highlightEmotion: r['highlight_emotion'] as String?,
    highlightIntensity: (r['highlight_intensity'] as num?)?.toInt(),
    highlightDetail: r['highlight_detail'] as String?,
    isBackfilled: ((r['is_backfilled'] as num?)?.toInt() ?? 0) == 1,
    revision: (r['revision'] as num?)?.toInt() ?? 1,
  );

  Future<void> upsertPreSleep(PreSleepLog log) async {
    // 编辑已有记录时 revision 自增，使引用该打点的旧 AI 观察失效（U03 验收）。
    await db.run(
      '''
INSERT INTO pre_sleep_logs(log_date, day_residue, caffeine, exercise, stress,
  incubation_goal, morning_sleep_quality, created_at,
  highlight, highlight_emotion, highlight_intensity, highlight_detail,
  is_backfilled, revision)
VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
ON CONFLICT(log_date) DO UPDATE SET
  day_residue = excluded.day_residue, caffeine = excluded.caffeine,
  exercise = excluded.exercise, stress = excluded.stress,
  incubation_goal = excluded.incubation_goal,
  morning_sleep_quality = excluded.morning_sleep_quality,
  highlight = excluded.highlight,
  highlight_emotion = excluded.highlight_emotion,
  highlight_intensity = excluded.highlight_intensity,
  highlight_detail = excluded.highlight_detail,
  is_backfilled = excluded.is_backfilled,
  revision = pre_sleep_logs.revision + 1''',
      [
        log.logDate,
        log.dayResidue,
        log.caffeine,
        log.exercise,
        log.stress,
        log.incubationGoal,
        log.morningSleepQuality,
        DreamTime.nowIso(),
        log.highlight,
        log.highlightEmotion,
        log.highlightIntensity,
        log.highlightDetail,
        log.isBackfilled ? 1 : 0,
        log.revision,
      ],
    );
  }

  /// 事后补记：醒来后补充前一晚的背景（U03 验收“事后补记”）。
  Future<void> backfillPreSleep(
    String dateKey, {
    required String highlight,
  }) async {
    final existing = await preSleep(dateKey);
    final now = DreamTime.nowIso();
    if (existing == null) {
      await upsertPreSleep(
        PreSleepLog(
          id: 0,
          logDate: dateKey,
          highlight: highlight,
          isBackfilled: true,
        ),
      );
      return;
    }
    await db.run(
      'UPDATE pre_sleep_logs SET highlight = ?, is_backfilled = 1, '
      'revision = revision + 1 WHERE log_date = ?',
      [highlight, dateKey],
    );
    // 保留 created_at 原值不便；此处显式记录补记不影响 created_at 语义。
    assert(now.isNotEmpty);
  }

  Future<void> deletePreSleep(String dateKey) async {
    await db.run('DELETE FROM pre_sleep_logs WHERE log_date = ?', [dateKey]);
  }

  // ---- 创作（F4.1 续写、F5.1 卡片、F6.1 周报草稿）----
  Future<List<Creation>> creations({bool onlyReal = true, String? type}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (onlyReal) {
      where.add(
        "(dream_id IS NULL OR dream_id IN (SELECT id FROM dreams WHERE is_sample = 0))",
      );
    }
    if (type != null) {
      where.add('type = ?');
      args.add(type);
    }
    final rows = await db.query(
      'SELECT * FROM creations ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY created_at DESC',
      args,
    );
    return rows.map(mapCreation).toList();
  }

  static Creation mapCreation(Map<String, Object?> r) => Creation(
    id: (r['id'] as num).toInt(),
    type: r['type'] as String,
    dreamId: (r['dream_id'] as num?)?.toInt(),
    seriesId: (r['series_id'] as num?)?.toInt(),
    contentText: r['content_text'] as String,
    imagePath: r['image_path'] as String?,
    paramsJson: r['params_json'] as String?,
    isAiGenerated: (r['is_ai_generated'] as num?) == 1,
    createdAt: r['created_at'] as String,
  );

  Future<Creation?> creation(int id) async {
    final rows = await db.query('SELECT * FROM creations WHERE id = ?', [id]);
    return rows.isEmpty ? null : mapCreation(rows.first);
  }

  Future<int> insertCreation({
    required CreationType type,
    required String content,
    int? dreamId,
    int? seriesId,
    bool isAiGenerated = false,
    Map<String, dynamic>? params,
    String? imagePath,
  }) async {
    await db.run(
      '''
INSERT INTO creations(type, dream_id, series_id, content_text, image_path, params_json, is_ai_generated, created_at)
VALUES (?, ?, ?, ?, ?, ?, ?, ?)''',
      [
        type.code,
        dreamId,
        seriesId,
        content,
        imagePath,
        params == null ? null : jsonEncode(params),
        isAiGenerated ? 1 : 0,
        DreamTime.nowIso(),
      ],
    );
    final r = await db.query('SELECT last_insert_rowid() AS id');
    return (r.first['id'] as num).toInt();
  }

  Future<void> updateCreation(
    int id,
    String content, {
    Map<String, dynamic>? params,
  }) async {
    await db.run(
      'UPDATE creations SET content_text = ?, params_json = COALESCE(?, params_json) WHERE id = ?',
      [content, params == null ? null : jsonEncode(params), id],
    );
  }

  Future<void> deleteCreation(int id) async {
    await db.run('DELETE FROM creations WHERE id = ?', [id]);
  }

  // ---- 分享记录（F5.2）----
  Future<void> logShare({
    required int creationId,
    required int redactionCount,
    required Set<String> types,
    String status = 'shared',
  }) async {
    await db.run(
      'INSERT INTO share_logs(creation_id, redaction_count, redaction_types, status, shared_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [creationId, redactionCount, types.join(','), status, DreamTime.nowIso()],
    );
  }

  Future<List<Map<String, Object?>>> shareLogs({int limit = 20}) =>
      db.query('SELECT * FROM share_logs ORDER BY id DESC LIMIT ?', [limit]);

  // ---- 提醒（F7.4，P1 简化）----
  Future<List<Map<String, Object?>>> reminders() =>
      db.query('SELECT * FROM reminders ORDER BY id');

  Future<int> saveReminder({
    required String kind,
    required String timeRule,
    bool enabled = true,
    int? id,
  }) async {
    if (id == null) {
      await db.run(
        'INSERT INTO reminders(kind, time_rule, enabled) VALUES (?, ?, ?)',
        [kind, timeRule, enabled ? 1 : 0],
      );
      final r = await db.query('SELECT last_insert_rowid() AS id');
      return (r.first['id'] as num).toInt();
    }
    await db.run(
      'UPDATE reminders SET time_rule = ?, enabled = ? WHERE id = ?',
      [timeRule, enabled ? 1 : 0, id],
    );
    return id;
  }

  Future<void> setReminderEnabled(int id, bool enabled) async {
    await db.run('UPDATE reminders SET enabled = ? WHERE id = ?', [
      enabled ? 1 : 0,
      id,
    ]);
  }

  Future<void> deleteReminder(int id) async {
    await db.run('DELETE FROM reminders WHERE id = ?', [id]);
  }

  // ---- 运行记录（F6.2，P2）----
  Future<int> startAgentRun(String kind) async {
    await db.run(
      "INSERT INTO agent_runs(kind, status, started_at, steps_json) VALUES (?, 'running', ?, '[]')",
      [kind, DreamTime.nowIso()],
    );
    final r = await db.query('SELECT last_insert_rowid() AS id');
    return (r.first['id'] as num).toInt();
  }

  Future<void> finishAgentRun(
    int id, {
    required String status,
    String? stopReason,
    List<Map<String, dynamic>>? steps,
  }) async {
    await db.run(
      'UPDATE agent_runs SET status = ?, stop_reason = ?, finished_at = ?, steps_json = COALESCE(?, steps_json) WHERE id = ?',
      [
        status,
        stopReason,
        DreamTime.nowIso(),
        steps == null ? null : jsonEncode(steps),
        id,
      ],
    );
  }

  Future<List<Map<String, Object?>>> agentRuns({int limit = 20}) =>
      db.query('SELECT * FROM agent_runs ORDER BY id DESC LIMIT ?', [limit]);

  /// 收起连载关系（M4 续梦的一部分）
  Future<void> unlinkSeries(int dreamId) async {
    await db.run('UPDATE dreams SET series_id = NULL WHERE id = ?', [dreamId]);
  }

  Future<int> createSeries(String title, {String? theme}) async {
    await db.run(
      'INSERT INTO dream_series(title, theme, created_at) VALUES (?, ?, ?)',
      [title, theme, DreamTime.nowIso()],
    );
    final r = await db.query('SELECT last_insert_rowid() AS id');
    return (r.first['id'] as num).toInt();
  }

  Future<void> linkSeries(int dreamId, int seriesId) async {
    await db.run('UPDATE dreams SET series_id = ? WHERE id = ?', [
      seriesId,
      dreamId,
    ]);
  }

  Future<List<Dream>> seriesDreams(int seriesId) async {
    final rows = await db.query(
      'SELECT * FROM dreams WHERE series_id = ? ORDER BY recorded_at',
      [seriesId],
    );
    return rows.map(DreamRepository.mapDream).toList();
  }
}
