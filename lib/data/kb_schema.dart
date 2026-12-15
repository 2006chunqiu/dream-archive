/// 解梦知识库的表结构（与个人梦境数据分库，独立版本、独立更新）。
///
/// 依据《解梦 AI 知识库完整建设方案》§六「数据模型与存储边界」：
/// 资料卡、图谱关系与索引随**同一发布版本**更新；公共查询只读已发布数据。
/// 版本通过 [version] 记录在 `kb_meta` 中，与 App 的安装包版本解耦。
class KbSchema {
  KbSchema._();

  /// 知识库结构版本（数据包格式版本，与 App 版本无关）。
  static const int version = 1;

  /// 建表语句。全部幂等，便于快照替换与重装。
  static const List<String> createStatements = [
    // ---- 概念词表（§二 词条怎样组织）----
    // 类型：意象 image / 动作 action / 人物角色 role / 地点 place /
    //       身体感受 sensation / 情绪 emotion / 情节 plot
    '''
CREATE TABLE IF NOT EXISTS kb_concepts (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL
    CHECK (kind IN ('image','action','role','place','sensation','emotion','plot')),
  name TEXT NOT NULL,
  name_trad TEXT,
  lang TEXT NOT NULL DEFAULT 'zh',
  disambig TEXT,
  created_at TEXT NOT NULL
)''',
    // 别名：覆盖「水」「蛇」等 1–2 字短词与简繁、异体、地域读法。
    // 方案 §九：FTS5 trigram 对不足三字的子串不命中，必须靠别名索引。
    '''
CREATE TABLE IF NOT EXISTS kb_aliases (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  concept_id TEXT NOT NULL,
  alias TEXT NOT NULL,
  alias_norm TEXT NOT NULL,
  lang TEXT NOT NULL DEFAULT 'zh',
  source_note TEXT,
  UNIQUE (concept_id, alias_norm),
  FOREIGN KEY (concept_id) REFERENCES kb_concepts(id) ON DELETE CASCADE
)''',
    // ---- 来源（§三 来源目录）----
    // 类型：science 睡眠科学 / psych_history 心理学思想史 /
    //       dream_book 民俗与历史梦书 / religion_lit 宗教与文学 /
    //       astrology 星座与象征 / personal 用户个人记录
    '''
CREATE TABLE IF NOT EXISTS kb_sources (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL
    CHECK (kind IN ('science','psych_history','dream_book','religion_lit','astrology','reflection','personal')),
  title TEXT NOT NULL,
  institution TEXT,
  created_at TEXT NOT NULL
)''',
    // 来源版本：一部作品可有多个版本（译本、写本、期刊版本）。
    // 方案要求记录：作者、译者、语言、日期、URL、许可、核对日期。
    '''
CREATE TABLE IF NOT EXISTS kb_source_versions (
  id TEXT PRIMARY KEY,
  source_id TEXT NOT NULL,
  edition TEXT,
  authors TEXT,
  translator TEXT,
  language TEXT NOT NULL DEFAULT 'zh',
  issued TEXT,
  identifier TEXT,
  identifier_type TEXT
    CHECK (identifier_type IS NULL OR identifier_type IN ('doi','pmid','catalog','isbn','url')),
  url TEXT,
  license TEXT,
  license_url TEXT,
  verified_at TEXT,
  notes TEXT,
  FOREIGN KEY (source_id) REFERENCES kb_sources(id) ON DELETE CASCADE
)''',
    // 片段：原文定位（页码 / 叶码 / 章节），以及可公开的内容级别。
    // public_level: full 可公开全文 / excerpt 可公开摘录 / summary 仅公开自写摘要
    // evidence_state（补订版附录）：目录已核 category / 官方说明已核 description /
    //   原文已核 verbatim —— 只有 verbatim 才允许 AI 引用支持性陈述。
    '''
CREATE TABLE IF NOT EXISTS kb_passages (
  id TEXT PRIMARY KEY,
  source_version_id TEXT NOT NULL,
  locator TEXT,
  public_level TEXT NOT NULL DEFAULT 'summary'
    CHECK (public_level IN ('full','excerpt','summary')),
  quote TEXT,
  summary TEXT,
  fingerprint TEXT,
  evidence_state TEXT NOT NULL DEFAULT 'category'
    CHECK (evidence_state IN ('category','description','verbatim')),
  FOREIGN KEY (source_version_id) REFERENCES kb_source_versions(id) ON DELETE CASCADE
)''',
    // 访问状态（补订版附录：访问、取证、许可三者分开保存）。
    // 记录入口、响应码、日期与失败类型；403 暂停重试。
    '''
CREATE TABLE IF NOT EXISTS kb_access_log (
  id TEXT PRIMARY KEY,
  source_version_id TEXT NOT NULL,
  entry_url TEXT NOT NULL,
  resource_kind TEXT NOT NULL DEFAULT 'page'
    CHECK (resource_kind IN ('page','catalog','iiif','original','api','pdf')),
  http_status INTEGER,
  outcome TEXT NOT NULL
    CHECK (outcome IN ('ok','forbidden','not_found','timeout','tls_error','captcha','unknown')),
  checked_at TEXT NOT NULL,
  note TEXT,
  FOREIGN KEY (source_version_id) REFERENCES kb_source_versions(id) ON DELETE CASCADE
)''',
    // ---- 资料卡与修订（§五 资料卡）----
    // 卡片稳定 ID + 不可变修订号；修订可撤回、可回滚。
    '''
CREATE TABLE IF NOT EXISTS kb_cards (
  id TEXT PRIMARY KEY,
  concept_id TEXT,
  kind TEXT NOT NULL
    CHECK (kind IN ('science','psych_history','dream_book','religion_lit','astrology','reflection','personal')),
  created_at TEXT NOT NULL,
  current_revision INTEGER NOT NULL DEFAULT 1,
  status TEXT NOT NULL DEFAULT 'published'
    CHECK (status IN ('draft','review','published','withdrawn')),
  FOREIGN KEY (concept_id) REFERENCES kb_concepts(id) ON DELETE SET NULL
)''',
    // 修订内容：一句核心陈述 + 适用情节 + 局限 + 适用范围。
    '''
CREATE TABLE IF NOT EXISTS kb_card_revisions (
  card_id TEXT NOT NULL,
  revision INTEGER NOT NULL,
  title TEXT NOT NULL,
  statement TEXT NOT NULL,
  applies TEXT,
  limits TEXT,
  scope TEXT,
  view_type TEXT NOT NULL DEFAULT 'background'
    CHECK (view_type IN ('background','textual','cultural','research','contrast')),
  region TEXT,
  era TEXT,
  lang TEXT NOT NULL DEFAULT 'zh',
  reviewed_at TEXT,
  review_note TEXT,
  PRIMARY KEY (card_id, revision),
  FOREIGN KEY (card_id) REFERENCES kb_cards(id) ON DELETE CASCADE
)''',
    // 卡片 ↔ 证据：标记「直接支持 / 提供背景 / 记录不同观点」。
    '''
CREATE TABLE IF NOT EXISTS kb_card_evidence (
  card_id TEXT NOT NULL,
  revision INTEGER NOT NULL,
  passage_id TEXT NOT NULL,
  evidence_role TEXT NOT NULL DEFAULT 'support'
    CHECK (evidence_role IN ('support','background','contrast')),
  editor_note TEXT,
  PRIMARY KEY (card_id, revision, passage_id),
  FOREIGN KEY (card_id) REFERENCES kb_cards(id) ON DELETE CASCADE,
  FOREIGN KEY (passage_id) REFERENCES kb_passages(id) ON DELETE CASCADE
)''',
    // ---- 图谱关系（§五 关系词表）----
    '''
CREATE TABLE IF NOT EXISTS kb_edges (
  id TEXT PRIMARY KEY,
  from_id TEXT NOT NULL,
  to_id TEXT NOT NULL,
  relation TEXT NOT NULL
    CHECK (relation IN ('synonym','broader','appears_in','discusses','contrasts')),
  card_id TEXT,
  revision INTEGER,
  rationale TEXT
)''',
    // ---- 审核与发布（§七 工作流 / §十二 版本分发）----
    '''
CREATE TABLE IF NOT EXISTS kb_releases (
  version TEXT PRIMARY KEY,
  schema_version INTEGER NOT NULL,
  published_at TEXT NOT NULL,
  card_count INTEGER NOT NULL DEFAULT 0,
  sha256 TEXT,
  notes TEXT,
  status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active','superseded','rolled_back'))
)''',
    // 用户对知识卡的反馈（§七 用户反馈直接定位卡片与修订版）
    '''
CREATE TABLE IF NOT EXISTS kb_feedback (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  card_id TEXT NOT NULL,
  revision INTEGER NOT NULL,
  type TEXT NOT NULL
    CHECK (type IN ('source_invalid','translation','scope_error','copyright','other')),
  detail TEXT,
  created_at TEXT NOT NULL
)''',
    // 元信息：当前生效的知识库版本、校验值、兼容信息
    '''
CREATE TABLE IF NOT EXISTS kb_meta (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
)''',
  ];

  /// 索引。方案 §九 要求别名优先精确命中，全文检索作为补充。
  static const List<String> indexStatements = [
    'CREATE INDEX IF NOT EXISTS idx_kb_alias_norm ON kb_aliases(alias_norm)',
    'CREATE INDEX IF NOT EXISTS idx_kb_cards_concept ON kb_cards(concept_id)',
    'CREATE INDEX IF NOT EXISTS idx_kb_cards_kind ON kb_cards(kind)',
    'CREATE INDEX IF NOT EXISTS idx_kb_rev_region ON kb_card_revisions(region)',
    'CREATE INDEX IF NOT EXISTS idx_kb_edges_from ON kb_edges(from_id)',
    'CREATE INDEX IF NOT EXISTS idx_kb_edges_to ON kb_edges(to_id)',
    'CREATE INDEX IF NOT EXISTS idx_kb_passage_ver ON kb_passages(source_version_id)',
  ];
}
