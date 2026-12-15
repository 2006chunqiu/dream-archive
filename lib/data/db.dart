import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

import 'schema.dart';

/// 数据库打开与查询执行层。
///
/// 表结构见 [DreamSchema]；本层只负责打开连接、执行 SQL 与映射结果，
/// 业务规则写在仓库层，便于单元测试。
class DreamDb {
  DreamDb._(this.db, this.dbPath);

  final QueryExecutor db;
  final String? dbPath;

  /// 中文短词（一到两字）走包含匹配；三字及以上在 FTS5 trigram 可用时走索引。
  /// 这里探测 trigram tokenizer 的实际可用性（F2.3 / T07）。
  bool ftsTrigramAvailable = false;

  static Future<DreamDb> open(String path) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final executor = NativeDatabase(file);
    final instance = DreamDb._(executor, path);
    await instance._openConnection();
    await instance._migrate();
    instance.ftsTrigramAvailable = await instance._probeTrigram();
    await instance._ensureFts();
    return instance;
  }

  /// 内存数据库（单元测试用）。
  static Future<DreamDb> openMemory() async {
    final executor = NativeDatabase.memory();
    final instance = DreamDb._(executor, null);
    await instance._openConnection();
    await instance._migrate();
    instance.ftsTrigramAvailable = await instance._probeTrigram();
    await instance._ensureFts();
    return instance;
  }

  /// 建立底层 SQLite 连接。
  ///
  /// drift 的 [NativeDatabase] 是**惰性打开**的：只有调用过
  /// [QueryExecutor.ensureOpen] 之后，内部的 `sqlite3` 句柄才会被创建。
  /// 本层直接使用 `runSelect`/`runCustom` 这类不经过 drift 生成代码的快捷方法，
  /// 它们不会触发打开动作，因此必须先显式打开一次，否则会命中
  /// `Null check operator used on a null value`。
  ///
  /// 表结构与版本的维护由 [_migrate] 手动完成，故 [QueryExecutorUser]
  /// 的钩子留空。
  Future<void> _openConnection() async {
    await db.ensureOpen(_DbUser());
    // SQLite 默认关闭外键约束，必须每条连接显式开启。
    // 否则删除梦境时关联表不会被级联清理，会留下孤儿数据。
    await db.runCustom('PRAGMA foreign_keys = ON', const []);
  }

  /// FTS5 trigram 虚表：仅当当前 SQLite 构建支持中文三元组时创建，
  /// 否则统一走包含匹配（§六 检索）。
  Future<void> _ensureFts() async {
    if (!ftsTrigramAvailable) return;
    await transaction(() async {
      final existing = await query(
        "SELECT sql FROM sqlite_master WHERE name = 'dreams_fts'",
      );
      final definition = existing.firstOrNull?['sql'] as String?;
      if (definition?.contains("content=''") ?? false) {
        // 旧的无内容索引不支持逐行删除。原始文本仍保存在 dreams。
        await run('DROP TABLE dreams_fts');
      }
      await run('''
CREATE VIRTUAL TABLE IF NOT EXISTS dreams_fts USING fts5(
  title, body, tokenize='trigram'
)''');
      final counts = (await query('''
SELECT (SELECT COUNT(*) FROM dreams WHERE status = 'ready') AS dreams,
       (SELECT COUNT(*) FROM dreams_fts) AS indexed
''')).single;
      if (counts['dreams'] != counts['indexed']) {
        await run('DELETE FROM dreams_fts');
        await run('''
INSERT INTO dreams_fts(rowid, title, body)
SELECT id, COALESCE(title, ''), COALESCE(transcript_clean, transcript_raw, '')
FROM dreams WHERE status = 'ready'
''');
      }
    });
  }

  Future<void> _migrate() async {
    final row = await query('PRAGMA user_version');
    final current = (row.first['user_version'] as num).toInt();

    // 结构性同步：建表与建索引语句均为幂等（IF NOT EXISTS），
    // 无论版本号如何都先执行一遍，避免“版本号已是最新但结构缺失”
    // 的半成品数据库（例如上次启动在中途崩溃）导致后续查询失败。
    for (final stmt in DreamSchema.createStatements) {
      await run(stmt);
    }

    if (current == 0) {
      await _seedSettings();
      await run('PRAGMA user_version = ${DreamSchema.version}');
    } else if (current < DreamSchema.version) {
      await _upgradeFrom(current);
      await run('PRAGMA user_version = ${DreamSchema.version}');
    }
  }

  Future<void> _upgradeFrom(int current) async {
    if (current < 2) {
      if (!await _columnExists('dreams', 'low_confidence_json')) {
        await run('ALTER TABLE dreams ADD COLUMN low_confidence_json TEXT');
      }
      if (!await _columnExists('dreams', 'audio_duration_ms')) {
        await run(
          'ALTER TABLE dreams ADD COLUMN audio_duration_ms INTEGER NOT NULL DEFAULT 0',
        );
      }
      if (!await _columnExists('dreams', 'scope')) {
        await run(
          "ALTER TABLE dreams ADD COLUMN scope TEXT NOT NULL DEFAULT 'personal'",
        );
      }
    }
    if (current < 3) {
      if (!await _columnExists('dream_people', 'persona')) {
        await run('ALTER TABLE dream_people ADD COLUMN persona TEXT');
      }
    }
    if (current < 4) {
      // v0.5（U03）：睡前打点新增「今天印象最深的一件事」与可选补充。
      // 旧的 day_residue（白天残留一句话）加载为首条经历，原文保留不丢。
      if (!await _columnExists('pre_sleep_logs', 'highlight')) {
        await run('ALTER TABLE pre_sleep_logs ADD COLUMN highlight TEXT');
      }
      if (!await _columnExists('pre_sleep_logs', 'highlight_emotion')) {
        await run(
          'ALTER TABLE pre_sleep_logs ADD COLUMN highlight_emotion TEXT',
        );
      }
      if (!await _columnExists('pre_sleep_logs', 'highlight_intensity')) {
        await run(
          'ALTER TABLE pre_sleep_logs ADD COLUMN highlight_intensity INTEGER',
        );
      }
      if (!await _columnExists('pre_sleep_logs', 'highlight_detail')) {
        await run(
          'ALTER TABLE pre_sleep_logs ADD COLUMN highlight_detail TEXT',
        );
      }
      if (!await _columnExists('pre_sleep_logs', 'is_backfilled')) {
        await run(
          'ALTER TABLE pre_sleep_logs ADD COLUMN is_backfilled INTEGER NOT NULL DEFAULT 0',
        );
      }
      if (!await _columnExists('pre_sleep_logs', 'revision')) {
        await run(
          'ALTER TABLE pre_sleep_logs ADD COLUMN revision INTEGER NOT NULL DEFAULT 1',
        );
      }
      // 旧数据迁移：把 day_residue 搬进 highlight（仅在 highlight 为空时）。
      await run(
        "UPDATE pre_sleep_logs SET highlight = day_residue "
        "WHERE highlight IS NULL AND day_residue IS NOT NULL AND TRIM(day_residue) <> ''",
      );
    }
    for (final stmt in DreamSchema.symbolIndexStatements) {
      await run(stmt);
    }
    await _seedSettings();
    await run('PRAGMA user_version = ${DreamSchema.version}');
  }

  Future<void> _seedSettings() async {
    for (final entry in const {
      'consent_asr': 'false',
      'consent_text': 'false',
      'consent_image': 'false',
      'consent_background': 'false',
      'consent_version': 'v0.2-2026-12',
      'service_provider': 'mock',
      'service_base_url': 'http://10.0.2.2:8787/v1',
      'service_chat_model': 'deepseek-chat',
      'service_embedding_model': 'dream-embed-v1',
      'service_asr_model': 'whisper-1',
      'highlight_low_confidence': 'true',
      'onboarded': 'false',
      'gesture_check_version': '',
    }.entries) {
      await run(
        'INSERT OR IGNORE INTO app_settings(key, value) VALUES (?, ?)',
        [entry.key, entry.value],
      );
    }
  }

  Future<bool> _columnExists(String table, String column) async {
    final r = await query('PRAGMA table_info($table)');
    return r.any((c) => c['name'] == column);
  }

  Future<bool> _probeTrigram() async {
    try {
      await run('DROP TABLE IF EXISTS _trigram_probe');
      await run(
        "CREATE VIRTUAL TABLE _trigram_probe USING fts5(body, tokenize='trigram')",
      );
      await run("INSERT INTO _trigram_probe(body) VALUES ('我走了很久还是同一层楼梯')");
      final r = await query(
        "SELECT count(*) AS n FROM _trigram_probe WHERE body MATCH '一层楼'",
      );
      final ok = ((r.first['n'] as num?)?.toInt() ?? 0) > 0;
      await run('DROP TABLE IF EXISTS _trigram_probe');
      return ok;
    } catch (_) {
      return false;
    }
  }

  final Object _transactionKey = Object();
  QueryExecutor get _executor =>
      Zone.current[_transactionKey] as QueryExecutor? ?? db;

  Future<void> run(String sql, [List<Object?> params = const []]) async {
    await _executor.runCustom(sql, params);
  }

  Future<List<Map<String, Object?>>> query(
    String sql, [
    List<Object?> params = const [],
  ]) async {
    return _executor.runSelect(sql, params);
  }

  Future<int> update(String sql, List<Object?> params) =>
      _executor.runUpdate(sql, params);

  /// 事务：嵌套调用时复用最外层事务。
  ///
  /// 独立调用由 Drift 串行处理。只有当前异步调用链的嵌套事务复用执行器。
  Future<T> transaction<T>(Future<T> Function() action) async {
    if (Zone.current[_transactionKey] != null) return action();
    final tx = db.beginTransaction();
    await tx.ensureOpen(_DbUser());
    try {
      final value = await runZoned(action, zoneValues: {_transactionKey: tx});
      await tx.send();
      return value;
    } catch (_) {
      await tx.rollback();
      rethrow;
    }
  }

  Future<void> close() async {
    await db.close();
  }

  String get displayPath => dbPath == null ? '(内存数据库)' : p.basename(dbPath!);
}

/// 供 [QueryExecutor.ensureOpen] 使用的占位实现。
///
/// 本项目的表结构、版本号与迁移全部由 [DreamDb] 手动管理（见 `schema.dart`），
/// 因此：
/// - [schemaVersion] 必须返回 0：drift 在打开连接时会把该值写入
///   `PRAGMA user_version`，若返回真实版本号，[DreamDb._migrate] 会误判为
///   “已是最新结构”从而跳过建表；
/// - [beforeOpen] 保持空实现，迁移由 [DreamDb._migrate] 负责。
class _DbUser extends QueryExecutorUser {
  @override
  int get schemaVersion => 0;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}
