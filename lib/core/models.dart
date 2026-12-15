import 'dart:convert';

/// 受控情绪枚举（提示词约定：mood 为受控枚举）。
enum Mood {
  calm('calm', '平静'),
  joy('joy', '喜悦'),
  wonder('wonder', '惊奇'),
  longing('longing', '思念'),
  sad('sad', '低落'),
  fear('fear', '害怕'),
  angry('angry', '愤怒'),
  confused('confused', '困惑'),
  tense('tense', '紧张');

  const Mood(this.code, this.label);
  final String code;
  final String label;

  static Mood? fromCode(String? code) {
    if (code == null) return null;
    for (final m in Mood.values) {
      if (m.code == code) return m;
    }
    return null;
  }

  static List<String> get codes => Mood.values.map((m) => m.code).toList();
}

/// 梦的状态机（需求文档 §六 状态与重试）
/// recording → local_draft | pending_asr → pending_ai | review → ready
enum DreamStatus {
  recording('recording', '录音中'),
  localDraft('local_draft', '本地草稿'),
  pendingAsr('pending_asr', '等待转写'),
  pendingAi('pending_ai', '等待整理'),
  review('review', '待确认'),
  ready('ready', '已入库');

  const DreamStatus(this.code, this.label);
  final String code;
  final String label;

  static DreamStatus fromCode(String? code) {
    for (final s in DreamStatus.values) {
      if (s.code == code) return s;
    }
    return DreamStatus.localDraft;
  }

  /// 未入库（草稿族）状态——搜索、统计、观察默认排除。
  bool get isDraft => this != DreamStatus.ready;
}

/// 意象类别（symbols.kind）
enum SymbolKind {
  object('object', '物象'),
  place('place', '场景'),
  animal('animal', '动物'),
  person('person', '人物'),
  action('action', '动作'),
  feeling('feeling', '感受'),
  other('other', '其他');

  const SymbolKind(this.code, this.label);
  final String code;
  final String label;

  static SymbolKind fromCode(String? code) {
    for (final k in SymbolKind.values) {
      if (k.code == code) return k;
    }
    return SymbolKind.other;
  }
}

/// 观察视角（interpretations.lens）
enum ObservationLens {
  narrative('narrative', '叙事情绪'),
  personal('personal', '个人意象'),
  residue('residue', '白天残留');

  const ObservationLens(this.code, this.label);
  final String code;
  final String label;

  static ObservationLens fromCode(String? code) {
    for (final l in ObservationLens.values) {
      if (l.code == code) return l;
    }
    return ObservationLens.personal;
  }
}

/// 来源字段（证据定位用）。取值与 dreams 表列名一致。
enum EvidenceField {
  transcriptClean('transcript_clean', '校订文本'),
  followupAnswer('followup_answer', '追问答案'),
  preSleep('pre_sleep', '睡前打点');

  const EvidenceField(this.code, this.label);
  final String code;
  final String label;

  static EvidenceField fromCode(String? code) {
    for (final f in EvidenceField.values) {
      if (f.code == code) return f;
    }
    return EvidenceField.transcriptClean;
  }
}

/// 梦条目（dreams）
class Dream {
  Dream({
    required this.id,
    required this.nightDate,
    required this.recordedAt,
    this.audioPath,
    this.audioDurationMs = 0,
    this.transcriptRaw,
    this.transcriptClean,
    this.lowConfidenceJson,
    this.title,
    this.summary,
    this.mood,
    this.moodIntensity,
    this.isLucid = false,
    this.isNightmare = false,
    this.isInterrupted = false,
    this.wakeMode = 'voice',
    this.seriesId,
    this.status = DreamStatus.localDraft,
    this.isSample = false,
    this.revision = 1,
    this.proposalJson,
    this.jobJson,
    this.createdAt,
    this.updatedAt,
  });

  final int id;
  final String nightDate;
  final String recordedAt;
  final String? audioPath;
  final int audioDurationMs;

  /// AI 转写原文（只读，不被用户校对覆盖）。
  final String? transcriptRaw;

  /// 用户校订文本（可编辑）。
  final String? transcriptClean;

  /// 低置信片段：[{start,end}]，服务返回置信度时使用。
  final String? lowConfidenceJson;

  final String? title;
  final String? summary;
  final String? mood;
  final int? moodIntensity;
  final bool isLucid;
  final bool isNightmare;
  final bool isInterrupted;
  final String wakeMode;
  final int? seriesId;
  final DreamStatus status;
  final bool isSample;

  /// 用于拒收旧响应。
  final int revision;
  final String? proposalJson;
  final String? jobJson;
  final String? createdAt;
  final String? updatedAt;

  Mood? get moodEnum => Mood.fromCode(mood);

  String get text => (transcriptClean ?? transcriptRaw ?? '').trim();

  List<LowConfSpan> get lowConfidenceSpans {
    if (lowConfidenceJson == null || lowConfidenceJson!.isEmpty) {
      return const [];
    }
    try {
      final list = jsonDecode(lowConfidenceJson!) as List;
      return list
          .map((e) => LowConfSpan.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Dream copyWith({
    String? nightDate,
    String? audioPath,
    int? audioDurationMs,
    String? transcriptRaw,
    String? transcriptClean,
    bool clearTranscript = false,
    String? lowConfidenceJson,
    String? title,
    bool clearTitle = false,
    String? summary,
    bool clearSummary = false,
    String? mood,
    bool clearMood = false,
    int? moodIntensity,
    bool? isLucid,
    bool? isNightmare,
    bool? isInterrupted,
    String? wakeMode,
    int? seriesId,
    bool clearSeries = false,
    DreamStatus? status,
    bool? isSample,
    int? revision,
    String? proposalJson,
    bool clearProposal = false,
    String? jobJson,
    bool clearJob = false,
  }) {
    return Dream(
      id: id,
      nightDate: nightDate ?? this.nightDate,
      recordedAt: recordedAt,
      audioPath: audioPath ?? this.audioPath,
      audioDurationMs: audioDurationMs ?? this.audioDurationMs,
      transcriptRaw: clearTranscript
          ? null
          : (transcriptRaw ?? this.transcriptRaw),
      transcriptClean: clearTranscript
          ? null
          : (transcriptClean ?? this.transcriptClean),
      lowConfidenceJson: clearTranscript
          ? null
          : (lowConfidenceJson ?? this.lowConfidenceJson),
      title: clearTitle ? null : (title ?? this.title),
      summary: clearSummary ? null : (summary ?? this.summary),
      mood: clearMood ? null : (mood ?? this.mood),
      moodIntensity: clearMood ? null : (moodIntensity ?? this.moodIntensity),
      isLucid: isLucid ?? this.isLucid,
      isNightmare: isNightmare ?? this.isNightmare,
      isInterrupted: isInterrupted ?? this.isInterrupted,
      wakeMode: wakeMode ?? this.wakeMode,
      seriesId: clearSeries ? null : (seriesId ?? this.seriesId),
      status: status ?? this.status,
      isSample: isSample ?? this.isSample,
      revision: revision ?? this.revision,
      proposalJson: clearProposal ? null : (proposalJson ?? this.proposalJson),
      jobJson: clearJob ? null : (jobJson ?? this.jobJson),
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}

class LowConfSpan {
  LowConfSpan({required this.start, required this.end});
  final int start;
  final int end;

  factory LowConfSpan.fromJson(Map<String, dynamic> j) => LowConfSpan(
    start: (j['start'] as num?)?.toInt() ?? 0,
    end: (j['end'] as num?)?.toInt() ?? 0,
  );

  Map<String, dynamic> toJson() => {'start': start, 'end': end};
}

/// 结构化抽取提案（写库前存 proposal_json）
class DreamProposal {
  DreamProposal({
    this.title,
    this.summary,
    this.mood,
    this.moodIntensity,
    this.symbols = const [],
    this.people = const [],
    this.isInterrupted,
    this.validated = false,
    this.warnings = const [],
  });

  String? title;
  String? summary;
  String? mood;
  int? moodIntensity;
  List<ProposedSymbol> symbols;
  List<ProposedPerson> people;
  bool? isInterrupted;

  /// 是否通过代码校验（字段、枚举、原话字面匹配）。
  bool validated;
  List<String> warnings;

  Map<String, dynamic> toJson() => {
    'title': title,
    'summary': summary,
    'mood': mood,
    'mood_intensity': moodIntensity,
    'symbols': symbols.map((s) => s.toJson()).toList(),
    'people': people.map((p) => p.toJson()).toList(),
    'is_interrupted': isInterrupted,
    'validated': validated,
    'warnings': warnings,
  };

  static DreamProposal fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return DreamProposal();
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return DreamProposal.fromJson(j);
    } catch (_) {
      return DreamProposal();
    }
  }

  factory DreamProposal.fromJson(Map<String, dynamic> j) => DreamProposal(
    title: j['title'] as String?,
    summary: j['summary'] as String?,
    mood: j['mood'] as String?,
    moodIntensity: (j['mood_intensity'] as num?)?.toInt(),
    symbols: ((j['symbols'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ProposedSymbol.fromJson)
        .toList(),
    people: ((j['people'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ProposedPerson.fromJson)
        .toList(),
    isInterrupted: j['is_interrupted'] as bool?,
    validated: j['validated'] == true,
    warnings: ((j['warnings'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList(),
  );
}

class ProposedSymbol {
  ProposedSymbol({required this.name, required this.kind, this.quote});
  final String name;
  final String kind;
  final String? quote;

  Map<String, dynamic> toJson() => {'name': name, 'kind': kind, 'quote': quote};

  factory ProposedSymbol.fromJson(Map<String, dynamic> j) => ProposedSymbol(
    name: (j['name'] ?? '').toString(),
    kind: (j['kind'] ?? 'other').toString(),
    quote: j['quote']?.toString(),
  );
}

class ProposedPerson {
  ProposedPerson({required this.alias, this.quote});
  final String alias;
  final String? quote;

  Map<String, dynamic> toJson() => {'alias': alias, 'quote': quote};

  factory ProposedPerson.fromJson(Map<String, dynamic> j) => ProposedPerson(
    alias: (j['alias'] ?? '').toString(),
    quote: j['quote']?.toString(),
  );
}

/// 意象词条与梦的关联（dream_symbols）
class DreamSymbolLink {
  DreamSymbolLink({
    required this.symbolId,
    required this.name,
    required this.kind,
    this.evidenceQuote,
    this.salience = 1,
    this.isDreamSign = false,
  });

  final int symbolId;
  final String name;
  final String kind;
  final String? evidenceQuote;
  final int salience;
  final bool isDreamSign;

  SymbolKind get kindEnum => SymbolKind.fromCode(kind);
}

class PersonLink {
  PersonLink({
    required this.personId,
    required this.alias,
    this.displayName,
    this.relation,
    this.role,
    this.persona,
  });
  final int personId;
  final String alias;
  final String? displayName;
  final String? relation;
  final String? role;

  /// 人物在梦中的描述（来源：dream_people.persona，迁移 v3）
  final String? persona;

  String get label => (displayName?.trim().isNotEmpty ?? false)
      ? displayName!
      : (alias.trim().isEmpty ? '未命名人物' : alias);
}

/// 意象词条统计（来自 SQL，数字由代码填入）
class SymbolStat {
  SymbolStat({
    required this.symbolId,
    required this.name,
    required this.kind,
    required this.dreamCount,
    required this.totalDreams,
    required this.lastSeen,
    required this.firstSeen,
    required this.moodCounts,
  });

  final int symbolId;
  final String name;
  final String kind;
  final int dreamCount;
  final int totalDreams;
  final String? lastSeen;
  final String? firstSeen;

  /// 情绪 → 出现场次，按次数降序。
  final Map<String, int> moodCounts;

  SymbolKind get kindEnum => SymbolKind.fromCode(kind);
}

/// 一场梦的统计摘要（供观察取证、统计页）
class DreamStatSnapshot {
  DreamStatSnapshot({
    required this.dreamCount,
    required this.fromDate,
    required this.toDate,
    required this.moodCounts,
    required this.symbolCounts,
    required this.lucidCount,
    required this.nightmareCount,
  });

  final int dreamCount;
  final String? fromDate;
  final String? toDate;
  final Map<String, int> moodCounts;
  final List<MapEntry<String, int>> symbolCounts;
  final int lucidCount;
  final int nightmareCount;
}

/// 证据条目（编号绑定梦 ID、revision、字段与片段）
class EvidenceSpan {
  EvidenceSpan({
    required this.id,
    required this.dreamId,
    required this.revision,
    required this.field,
    required this.text,
    this.occurredAt,
    this.title,
    this.sourceRef,
  });

  /// 证据编号，形如 E1、E2。
  final String id;
  final int dreamId;
  final int revision;
  final EvidenceField field;
  final String text;
  final String? occurredAt;
  final String? title;

  /// 追问答案时指向 followups.id。
  final int? sourceRef;

  Map<String, dynamic> toJson() => {
    'id': id,
    'dream_id': dreamId,
    'revision': revision,
    'field': field.code,
    'text': text,
  };

  static EvidenceSpan fromJson(Map<String, dynamic> j) => EvidenceSpan(
    id: (j['id'] ?? '').toString(),
    dreamId: (j['dream_id'] as num?)?.toInt() ?? 0,
    revision: (j['revision'] as num?)?.toInt() ?? 0,
    field: EvidenceField.fromCode(j['field'] as String?),
    text: (j['text'] ?? '').toString(),
    sourceRef: (j['source_ref'] as num?)?.toInt(),
  );
}

/// 一条观察：正文 + 引用编号（观察提示词约定字段 text / evidence_ids）
class ObservationCandidate {
  ObservationCandidate({required this.text, required this.evidenceIds});
  final String text;
  final List<String> evidenceIds;
}

/// 已保存的解读/观察（interpretations）
class Interpretation {
  Interpretation({
    required this.id,
    required this.dreamId,
    this.symbolId,
    required this.lens,
    required this.content,
    required this.evidenceJson,
    this.resonance,
    this.userNote,
    this.safetyFlag = 'ok',
    required this.createdAt,
  });

  final int id;
  final int dreamId;
  final int? symbolId;
  final String lens;
  final String content;
  final String evidenceJson;
  final String? resonance;
  final String? userNote;
  final String safetyFlag;
  final String createdAt;

  ObservationLens get lensEnum => ObservationLens.fromCode(lens);

  List<EvidenceSpan> get evidence {
    try {
      final list = jsonDecode(evidenceJson) as List;
      return list
          .whereType<Map<String, dynamic>>()
          .map(EvidenceSpan.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }
}

/// 追问（followups）
class Followup {
  Followup({
    required this.id,
    required this.dreamId,
    required this.question,
    this.answer,
    this.skipped = false,
    required this.askedAt,
  });
  final int id;
  final int dreamId;
  final String question;
  final String? answer;
  final bool skipped;
  final String askedAt;
}

/// 睡前打点（pre_sleep_logs）
class PreSleepLog {
  PreSleepLog({
    required this.id,
    required this.logDate,
    this.dayResidue,
    this.caffeine,
    this.exercise,
    this.stress,
    this.incubationGoal,
    this.morningSleepQuality,
    this.highlight,
    this.highlightEmotion,
    this.highlightIntensity,
    this.highlightDetail,
    this.isBackfilled = false,
    this.revision = 1,
  });

  final int id;
  final String logDate;

  /// 旧字段（v0.2「白天残留一句话」）。v0.5 起迁入 [highlight]，此处保留原值。
  final String? dayResidue;
  final String? caffeine;
  final String? exercise;
  final int? stress;
  final String? incubationGoal;
  final int? morningSleepQuality;

  /// v0.5（U03）：今天印象最深的一件事。
  final String? highlight;

  /// 当时情绪（受控枚举值，可空）。
  final String? highlightEmotion;

  /// 强度 1–5（可空）。
  final int? highlightIntensity;

  /// 可选补充：当时感受、经过或原因。
  final String? highlightDetail;

  /// 是否为事后补记（醒来后才补写）。
  final bool isBackfilled;

  /// 修订号：编辑后自增，用于让旧的 AI 引用失效。
  final int revision;

  /// 是否有可展示的白天经历。
  bool get hasHighlight => (highlight ?? '').trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
    'log_date': logDate,
    'day_residue': dayResidue,
    'caffeine': caffeine,
    'exercise': exercise,
    'stress': stress,
    'incubation_goal': incubationGoal,
    'morning_sleep_quality': morningSleepQuality,
    'highlight': highlight,
    'highlight_emotion': highlightEmotion,
    'highlight_intensity': highlightIntensity,
    'highlight_detail': highlightDetail,
    'is_backfilled': isBackfilled ? 1 : 0,
    'revision': revision,
  };
}

/// 创作（creations）：续写、卡片、年报、周报、引导
enum CreationType {
  continuation('continuation', '续写'),
  card('card', '卡片'),
  annual('annual', '年度'),
  weekly('weekly', '周报'),
  guidance('guidance', '引导');

  const CreationType(this.code, this.label);
  final String code;
  final String label;

  static CreationType fromCode(String? code) {
    for (final t in CreationType.values) {
      if (t.code == code) return t;
    }
    return CreationType.continuation;
  }
}

class Creation {
  Creation({
    required this.id,
    required this.type,
    this.dreamId,
    this.seriesId,
    required this.contentText,
    this.imagePath,
    this.paramsJson,
    this.isAiGenerated = false,
    required this.createdAt,
  });

  final int id;
  final String type;
  final int? dreamId;
  final int? seriesId;
  final String contentText;
  final String? imagePath;
  final String? paramsJson;
  final bool isAiGenerated;
  final String createdAt;

  CreationType get typeEnum => CreationType.fromCode(type);

  String? get title {
    if (paramsJson == null || paramsJson!.isEmpty) return null;
    try {
      final j = jsonDecode(paramsJson!) as Map<String, dynamic>;
      final t = j['title'];
      return t is String && t.trim().isNotEmpty ? t.trim() : null;
    } catch (_) {
      return null;
    }
  }
}

/// AI 任务状态（job_json）
class DreamJob {
  DreamJob({
    required this.stage,
    this.consentVersion,
    this.scopes = const [],
    this.attempts = 0,
    this.nextRetryAt,
    this.taskId,
    this.pausedReason,
    this.lastError,
  });

  /// asr | extract | observation
  final String stage;
  final String? consentVersion;
  final List<String> scopes;
  final int attempts;
  final String? nextRetryAt;
  final String? taskId;

  /// 暂停原因：unauthorized / key_invalid / quota / offline / safety
  final String? pausedReason;
  final String? lastError;

  DreamJob copyWith({
    int? attempts,
    String? nextRetryAt,
    String? pausedReason,
    bool clearPaused = false,
    String? lastError,
    String? stage,
    String? consentVersion,
    List<String>? scopes,
  }) => DreamJob(
    stage: stage ?? this.stage,
    consentVersion: consentVersion ?? this.consentVersion,
    scopes: scopes ?? this.scopes,
    attempts: attempts ?? this.attempts,
    nextRetryAt: nextRetryAt ?? this.nextRetryAt,
    taskId: taskId,
    pausedReason: clearPaused ? null : (pausedReason ?? this.pausedReason),
    lastError: lastError ?? this.lastError,
  );

  static const int maxAutoAttempts = 3;

  Map<String, dynamic> toJson() => {
    'stage': stage,
    'consent_version': consentVersion,
    'scopes': scopes,
    'attempts': attempts,
    'next_retry_at': nextRetryAt,
    'task_id': taskId,
    'paused_reason': pausedReason,
    'last_error': lastError,
  };

  static DreamJob? tryParse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return DreamJob.fromJson(j);
    } catch (_) {
      return null;
    }
  }

  factory DreamJob.fromJson(Map<String, dynamic> j) => DreamJob(
    stage: (j['stage'] ?? 'extract').toString(),
    consentVersion: j['consent_version'] as String?,
    scopes: ((j['scopes'] as List?) ?? const []).map((e) => '$e').toList(),
    attempts: (j['attempts'] as num?)?.toInt() ?? 0,
    nextRetryAt: j['next_retry_at'] as String?,
    taskId: j['task_id'] as String?,
    pausedReason: j['paused_reason'] as String?,
    lastError: j['last_error'] as String?,
  );

  String toJsonString() => jsonEncode(toJson());
}
