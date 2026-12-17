/// 18 张 SQLite 业务表（需求文档 §六 数据设计）
///
/// 约定：
/// - 时间戳存 UTC（`*_at` 字段），格式为 ISO-8601；
/// - `night_date` / `log_date` 保留用户确认的本地夜晚日期（yyyy-mm-dd）；
/// - 启用外键与枚举 CHECK 约束；
/// - `scope` 区分真实记录（personal）与示例库（sample），
///   示例默认从个人统计、检索上下文与周报中排除（F7.3 / T08）。
class DreamSchema {
  DreamSchema._();

  static const int version = 5;

  static final List<String> createStatements = [
    // ---- 1. dreams 原梦 ----
    '''
CREATE TABLE IF NOT EXISTS dreams (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  night_date TEXT NOT NULL,
  recorded_at TEXT NOT NULL,
  audio_path TEXT,
  audio_duration_ms INTEGER NOT NULL DEFAULT 0,
  transcript_raw TEXT,
  transcript_clean TEXT,
  low_confidence_json TEXT,
  title TEXT,
  summary TEXT,
  mood TEXT,
  mood_intensity INTEGER,
  is_lucid INTEGER NOT NULL DEFAULT 0,
  is_nightmare INTEGER NOT NULL DEFAULT 0,
  is_interrupted INTEGER NOT NULL DEFAULT 0,
  wake_mode TEXT NOT NULL DEFAULT 'voice'
    CHECK (wake_mode IN ('voice','text','sample','alarm')),
  series_id INTEGER REFERENCES dream_series(id) ON DELETE SET NULL,
  status TEXT NOT NULL DEFAULT 'local_draft'
    CHECK (status IN ('recording','local_draft','pending_asr','pending_ai','review','ready')),
  is_sample INTEGER NOT NULL DEFAULT 0,
  scope TEXT NOT NULL DEFAULT 'personal' CHECK (scope IN ('personal','sample')),
  revision INTEGER NOT NULL DEFAULT 1,
  proposal_json TEXT,
  job_json TEXT,
  embedding BLOB,
  embedding_model TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''',
    // ---- 2. followups 追问 ----
    '''
CREATE TABLE IF NOT EXISTS followups (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  dream_id INTEGER NOT NULL REFERENCES dreams(id) ON DELETE CASCADE,
  question TEXT NOT NULL,
  answer TEXT,
  skipped INTEGER NOT NULL DEFAULT 0,
  asked_at TEXT NOT NULL
)''',
    // ---- 3. symbols 意象规范名 ----
    '''
CREATE TABLE IF NOT EXISTS symbols (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  normalized_name TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'other'
    CHECK (kind IN ('object','place','animal','person','action','feeling','other')),
  is_dream_sign INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  UNIQUE (normalized_name, kind)
)''',
    // ---- 4. dream_symbols ----
    '''
CREATE TABLE IF NOT EXISTS dream_symbols (
  dream_id INTEGER NOT NULL REFERENCES dreams(id) ON DELETE CASCADE,
  symbol_id INTEGER NOT NULL REFERENCES symbols(id) ON DELETE CASCADE,
  evidence_quote TEXT,
  salience INTEGER NOT NULL DEFAULT 1,
  PRIMARY KEY (dream_id, symbol_id)
)''',
    // ---- 5. people 存档人物 ----
    '''
CREATE TABLE IF NOT EXISTS people (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  alias TEXT NOT NULL,
  display_name TEXT,
  relation TEXT,
  created_at TEXT NOT NULL
)''',
    // ---- 6. dream_people ----
    '''
CREATE TABLE IF NOT EXISTS dream_people (
  dream_id INTEGER NOT NULL REFERENCES dreams(id) ON DELETE CASCADE,
  person_id INTEGER NOT NULL REFERENCES people(id) ON DELETE CASCADE,
  role TEXT,
  persona TEXT,
  PRIMARY KEY (dream_id, person_id)
)''',
    // ---- 7. pre_sleep_logs 睡前打点 ----
    '''
CREATE TABLE IF NOT EXISTS pre_sleep_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  log_date TEXT NOT NULL UNIQUE,
  day_residue TEXT,
  caffeine TEXT,
  exercise TEXT,
  stress INTEGER,
  incubation_goal TEXT,
  morning_sleep_quality INTEGER,
  created_at TEXT NOT NULL,
  -- v0.5（U03）：今天印象最深的一件事与可选补充
  highlight TEXT,
  highlight_emotion TEXT,
  highlight_intensity INTEGER,
  highlight_detail TEXT,
  is_backfilled INTEGER NOT NULL DEFAULT 0,
  revision INTEGER NOT NULL DEFAULT 1
)''',
    // v5. 每场梦保存一份综合解读。原始片段从各自数据表按需读取。
    '''
CREATE TABLE IF NOT EXISTS guided_readings(
  dream_id INTEGER PRIMARY KEY REFERENCES dreams(id) ON DELETE CASCADE,
  days INTEGER NOT NULL,
  pinned TEXT,
  selection TEXT NOT NULL,
  fingerprint TEXT NOT NULL,
  dependencies TEXT NOT NULL,
  result TEXT NOT NULL,
  created_at TEXT NOT NULL
)''',
    // 删改引用过的旧梦或打点时一并撤下已保存的解读，避免遗留个人信息。
    for (final event in ['DELETE', 'UPDATE'])
      for (final source in ['dreams', 'pre_sleep_logs'])
        '''CREATE TRIGGER IF NOT EXISTS clear_reading_${source}_$event
          BEFORE $event ${event == 'UPDATE' && source == 'dreams' ? 'OF revision,night_date,status,is_sample,scope,transcript_clean,transcript_raw,mood,mood_intensity' : ''} ON $source
          BEGIN DELETE FROM guided_readings WHERE instr(dependencies,
            '|${source == 'dreams' ? 'd' : 's'}' || OLD.id || '|') > 0; END''',
    // ---- 8. interpretations 观察/解读 ----
    '''
CREATE TABLE IF NOT EXISTS interpretations (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  dream_id INTEGER REFERENCES dreams(id) ON DELETE CASCADE,
  symbol_id INTEGER REFERENCES symbols(id) ON DELETE CASCADE,
  lens TEXT NOT NULL DEFAULT 'personal'
    CHECK (lens IN ('narrative','personal','residue')),
  content TEXT NOT NULL,
  evidence_json TEXT NOT NULL DEFAULT '[]',
  resonance TEXT CHECK (resonance IS NULL OR resonance IN ('resonate','neutral','doubt')),
  user_note TEXT,
  safety_flag TEXT NOT NULL DEFAULT 'ok',
  created_at TEXT NOT NULL,
  CHECK (dream_id IS NOT NULL OR symbol_id IS NOT NULL)
)''',
    // ---- 9. dream_series 连载 ----
    '''
CREATE TABLE IF NOT EXISTS dream_series (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  theme TEXT,
  recap_text TEXT,
  last_recap_at TEXT,
  created_at TEXT NOT NULL
)''',
    // ---- 10. creations 创作 ----
    '''
CREATE TABLE IF NOT EXISTS creations (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  type TEXT NOT NULL
    CHECK (type IN ('continuation','card','annual','weekly','guidance')),
  dream_id INTEGER REFERENCES dreams(id) ON DELETE SET NULL,
  series_id INTEGER REFERENCES dream_series(id) ON DELETE SET NULL,
  content_text TEXT NOT NULL,
  image_path TEXT,
  params_json TEXT,
  is_ai_generated INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
)''',
    // ---- 11. share_logs 分享记录 ----
    '''
CREATE TABLE IF NOT EXISTS share_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  creation_id INTEGER NOT NULL REFERENCES creations(id) ON DELETE CASCADE,
  redaction_count INTEGER NOT NULL DEFAULT 0,
  redaction_types TEXT,
  status TEXT NOT NULL DEFAULT 'shared' CHECK (status IN ('shared','cancelled')),
  shared_at TEXT NOT NULL
)''',
    // ---- 12. reminders 提醒 ----
    '''
CREATE TABLE IF NOT EXISTS reminders (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL CHECK (kind IN ('alarm','pre_sleep','reality_check')),
  time_rule TEXT NOT NULL,
  params_json TEXT,
  enabled INTEGER NOT NULL DEFAULT 1,
  last_fired_at TEXT
)''',
    // ---- 13. experiments 自我观察实验 ----
    '''
CREATE TABLE IF NOT EXISTS experiments (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  hypothesis TEXT,
  start_date TEXT NOT NULL,
  end_date TEXT,
  metric TEXT,
  config_json TEXT,
  status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active','finished','abandoned'))
)''',
    // ---- 14. experiment_logs ----
    '''
CREATE TABLE IF NOT EXISTS experiment_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  experiment_id INTEGER NOT NULL REFERENCES experiments(id) ON DELETE CASCADE,
  log_date TEXT NOT NULL,
  checks_done INTEGER NOT NULL DEFAULT 0,
  lucid_dream_id INTEGER REFERENCES dreams(id) ON DELETE SET NULL,
  note TEXT,
  UNIQUE (experiment_id, log_date)
)''',
    // ---- 15. agent_runs 运行记录 ----
    '''
CREATE TABLE IF NOT EXISTS agent_runs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('running','done','stopped','failed')),
  started_at TEXT NOT NULL,
  finished_at TEXT,
  stop_reason TEXT,
  steps_json TEXT,
  output_creation_id INTEGER REFERENCES creations(id) ON DELETE SET NULL
)''',
    // ---- 16. ai_call_logs 调用日志（仅技术元数据） ----
    '''
CREATE TABLE IF NOT EXISTS ai_call_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  feature TEXT NOT NULL,
  provider TEXT,
  model TEXT,
  started_at TEXT NOT NULL,
  duration_ms INTEGER,
  status TEXT NOT NULL,
  error_code TEXT
)''',
    // ---- 17. app_settings ----
    '''
CREATE TABLE IF NOT EXISTS app_settings (
  key TEXT PRIMARY KEY,
  value TEXT
)''',
    // ---- 索引 ----
    'CREATE INDEX IF NOT EXISTS idx_dreams_recorded ON dreams(recorded_at DESC)',
    'CREATE INDEX IF NOT EXISTS idx_dreams_status ON dreams(status)',
    'CREATE INDEX IF NOT EXISTS idx_dreams_night ON dreams(night_date)',
    'CREATE INDEX IF NOT EXISTS idx_dream_symbols_symbol ON dream_symbols(symbol_id)',
    'CREATE INDEX IF NOT EXISTS idx_dream_people_person ON dream_people(person_id)',
    'CREATE INDEX IF NOT EXISTS idx_created_type ON creations(type)',
    'CREATE INDEX IF NOT EXISTS idx_followups_dream ON followups(dream_id)',
    'CREATE INDEX IF NOT EXISTS idx_interp_symbol ON interpretations(symbol_id)',
    'CREATE INDEX IF NOT EXISTS idx_ai_logs_started ON ai_call_logs(started_at DESC)',
  ];

  /// 词条索引（symbols 规范名变更后重建）
  static const List<String> symbolIndexStatements = [
    'CREATE INDEX IF NOT EXISTS idx_symbols_norm ON symbols(normalized_name)',
  ];
}
