import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

import 'kb_schema.dart';

/// 知识库卡片的查询结果（已展开当前修订与出处）。
class KbCard {
  KbCard({
    required this.id,
    required this.revision,
    required this.kind,
    required this.title,
    required this.statement,
    this.applies,
    this.limits,
    this.scope,
    this.viewType = 'background',
    this.region,
    this.era,
    this.reviewedAt,
    this.reviewNote,
    this.conceptId,
    this.conceptName,
    this.evidences = const [],
  });

  final String id;
  final int revision;
  final String kind;
  final String title;
  final String statement;
  final String? applies;
  final String? limits;
  final String? scope;
  final String viewType;
  final String? region;
  final String? era;
  final String? reviewedAt;
  final String? reviewNote;
  final String? conceptId;
  final String? conceptName;
  final List<KbEvidence> evidences;

  /// 资料类型的展示名（§五 关系与卡片的版本一起发布）。
  String get kindLabel => switch (kind) {
    'science' => '睡眠与梦境科学',
    'psych_history' => '心理学与思想史',
    'dream_book' => '民俗与历史梦书',
    'religion_lit' => '宗教、文学与民族志',
    'astrology' => '星座与象征传统',
    'reflection' => '自我提问',
    'personal' => '个人记录',
    _ => kind,
  };

  /// 是否可被 AI 引用为"支持性证据"。
  ///
  /// 补订版附录：「供 AI 引用的卡片必须有支持这条陈述的可核查材料。
  /// 用原件叶码、已获准的数字副本或可定位的出版物确认后再发布」。
  /// 因此只有存在 verbatim（原文已核）证据的卡片才可作为支持性引用；
  /// 仅有目录已核的卡片只能作为索引入口，界面上必须说明。
  bool get canSupportAiClaim =>
      kind != 'reflection' &&
      kind != 'astrology' &&
      evidences.any(
        (e) => e.evidenceState == 'verbatim' && e.role == 'support',
      );

  /// 最强取证状态（用于卡片角标）。
  String get evidenceState {
    if (evidences.any((e) => e.evidenceState == 'verbatim')) return 'verbatim';
    if (evidences.any((e) => e.evidenceState == 'description')) {
      return 'description';
    }
    return 'category';
  }

  String get evidenceLabel => kind == 'reflection'
      ? '原创练习'
      : kind == 'science' && evidenceState == 'description'
      ? '摘要导读'
      : switch (evidenceState) {
          'verbatim' => '原文已核',
          'description' => '背景资料',
          _ => '仅目录已核',
        };

  /// 视角类型（回答时用于分组：科学背景 / 历史理论 / 文化观点）。
  String get viewLabel => kind == 'reflection'
      ? '自我观察'
      : switch (viewType) {
          'background' => '研究背景',
          'textual' => '文本记载',
          'cultural' => '文化解释',
          'research' => '研究讨论',
          'contrast' => '不同观点',
          _ => viewType,
        };

  Map<String, dynamic> toJson() => {
    'id': id,
    'revision': revision,
    'kind': kind,
    'title': title,
    'statement': statement,
    'applies': applies,
    'limits': limits,
    'scope': scope,
    'view_type': viewType,
    'region': region,
    'era': era,
  };
}

/// 证据（片段 + 出处）。
class KbEvidence {
  KbEvidence({
    required this.passageId,
    required this.role,
    this.locator,
    this.quote,
    this.summary,
    this.publicLevel = 'summary',
    this.editorNote,
    required this.sourceTitle,
    required this.sourceKind,
    this.authors,
    this.issued,
    this.identifier,
    this.identifierType,
    this.url,
    this.license,
    this.edition,
    this.evidenceState = 'category',
  });

  final String passageId;
  final String role;
  final String? locator;
  final String? quote;
  final String? summary;
  final String publicLevel;
  final String? editorNote;
  final String sourceTitle;
  final String sourceKind;
  final String? authors;
  final String? issued;
  final String? identifier;
  final String? identifierType;
  final String? url;
  final String? license;
  final String? edition;

  /// 取证状态（补订版附录）：category 目录已核 / description 官方说明已核 / verbatim 原文已核。
  final String evidenceState;

  String get evidenceLabel => sourceKind == 'reflection'
      ? '原创练习'
      : sourceKind == 'science' && evidenceState == 'description'
      ? '摘要导读'
      : switch (evidenceState) {
          'verbatim' => '原文已核',
          'description' => '背景资料',
          _ => '目录已核',
        };

  String get roleLabel => switch (role) {
    'support' => '直接支持',
    'background' => '提供背景',
    'contrast' => '记录不同观点',
    _ => role,
  };

  /// 规范链接：DOI 优先补成 https 形式（方案要求"模型返回的 URL 由系统按资料卡补齐"）。
  String? get canonicalUrl {
    if (url != null && url!.isNotEmpty) return url;
    final id = identifier;
    if (id == null || id.isEmpty) return null;
    return switch (identifierType) {
      'doi' => 'https://doi.org/$id',
      'pmid' => 'https://pubmed.ncbi.nlm.nih.gov/$id/',
      _ => null,
    };
  }
}

/// 检索结果（含命中方式，便于界面说明"为什么命中"）。
class KbSearchHit {
  KbSearchHit({
    required this.card,
    required this.matchedBy,
    this.matchedAlias,
    this.score = 0,
  });

  final KbCard card;

  /// alias / concept / fulltext / topic
  final String matchedBy;
  final String? matchedAlias;
  final int score;

  String get matchedLabel => switch (matchedBy) {
    'alias' => '别名「${matchedAlias ?? ''}」',
    'concept' => '概念「${matchedAlias ?? ''}」',
    'fulltext' => '正文匹配',
    _ => '主题',
  };
}

/// 知识库：独立于个人梦境库，可整包替换（§十二 版本分发）。
class KbDatabase {
  KbDatabase._(this.db, this.path);

  final QueryExecutor db;
  final String? path;

  /// 当前生效的知识库版本（来自快照 manifest）。
  String? releaseVersion;

  static Future<KbDatabase> open(String dbPath) async {
    final file = File(dbPath);
    await file.parent.create(recursive: true);
    final executor = NativeDatabase(file);
    final inst = KbDatabase._(executor, dbPath);
    await inst._init();
    return inst;
  }

  static Future<KbDatabase> openMemory() async {
    final executor = NativeDatabase.memory();
    final inst = KbDatabase._(executor, null);
    await inst._init();
    return inst;
  }

  Future<void> _init() async {
    // 与个人库同样的问题：drift 惰性打开必须先 ensureOpen。
    await db.ensureOpen(_KbUser());
    await db.runCustom('PRAGMA foreign_keys = ON');
    for (final s in KbSchema.createStatements) {
      await db.runCustom(s);
    }
    await _extendKinds();
    for (final s in KbSchema.indexStatements) {
      await db.runCustom(s);
    }
    await db.runCustom(
      "INSERT OR IGNORE INTO kb_meta(key, value) VALUES ('schema_version', '${KbSchema.version}')",
    );
  }

  /// 旧库只有六种来源。只扩展公共表的 CHECK，不动个人数据或阅读反馈。
  Future<void> _extendKinds() async {
    final old = await query(
      "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('kb_cards','kb_sources') AND instr(sql,'reflection')=0",
    );
    if (old.isEmpty) return;
    await run('PRAGMA foreign_keys=OFF');
    try {
      await transaction((tx) async {
        for (final row in old) {
          final table = row['name'] as String;
          final stmt = KbSchema.createStatements.singleWhere(
            (q) => q.contains('CREATE TABLE IF NOT EXISTS $table ('),
          );
          await tx.run(stmt.replaceFirst('$table (', '${table}_new ('));
          await tx.run('INSERT INTO ${table}_new SELECT * FROM $table');
          await tx.run('DROP TABLE $table');
          await tx.run('ALTER TABLE ${table}_new RENAME TO $table');
        }
        if ((await tx.query('PRAGMA foreign_key_check')).isNotEmpty) {
          throw StateError('资料表迁移后关联不完整');
        }
      });
    } finally {
      await run('PRAGMA foreign_keys=ON');
    }
  }

  Future<List<Map<String, Object?>>> query(
    String sql, [
    List<Object?> params = const [],
  ]) => db.runSelect(sql, params);

  Future<void> run(String sql, [List<Object?> params = const []]) =>
      db.runCustom(sql, params);

  Future<int> installedReleaseNumber() async {
    final rows = await query(
      "SELECT value FROM kb_meta WHERE key='kb_release_number'",
    );
    return rows.isEmpty ? 0 : int.tryParse(rows.first['value'] as String) ?? 0;
  }

  // ---------------------------------------------------------------------
  // 检索（§九 中文检索）
  // ---------------------------------------------------------------------

  /// 规范化查询词：去空白、转小写。
  static String normalize(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');

  /// 主检索入口。
  ///
  /// 处理顺序（方案 §九 检索步骤）：
  /// 1. 精确命中别名（覆盖 1–2 字短词，绕过 FTS5 trigram 的限制）
  /// 2. 命中概念名
  /// 3. 长描述走全文匹配（标题/陈述/适用情节）
  /// 4. 按 conceptId / 类型 / 地区 / 时代过滤后重排
  Future<List<KbSearchHit>> search(
    String rawQuery, {
    String? kind,
    String? region,
    String? era,
    int limit = 40,
  }) async {
    if (kind == '') kind = null;
    if (region == '') region = null;
    if (era == '') era = null;
    final q = normalize(rawQuery);
    final hits = <String, KbSearchHit>{};

    if (q.isNotEmpty) {
      // 1) 别名精确命中（简繁/异体/短词）
      final aliasRows = await query(
        'SELECT concept_id, alias FROM kb_aliases WHERE alias_norm = ? OR (length(alias_norm)>=2 AND instr(?,alias_norm)>0) ORDER BY (alias_norm=?) DESC,length(alias_norm) DESC',
        [q, q, q],
      );
      for (final r in aliasRows) {
        final cid = r['concept_id'] as String;
        final alias = r['alias'] as String;
        for (final card in await cardsOfConcept(cid)) {
          hits.putIfAbsent(
            card.id,
            () => KbSearchHit(
              card: card,
              matchedBy: 'alias',
              matchedAlias: alias,
              score: normalize(alias) == q ? 100 : 85,
            ),
          );
        }
      }

      // 2) 概念名包含匹配（「楼梯间」→「楼梯」）
      final conceptRows = await query(
        "SELECT id, name FROM kb_concepts WHERE name LIKE ? OR COALESCE(name_trad,'') LIKE ?",
        ['%$rawQuery%', '%$rawQuery%'],
      );
      for (final r in conceptRows) {
        final cid = r['id'] as String;
        final name = r['name'] as String;
        for (final card in await cardsOfConcept(cid)) {
          final prev = hits[card.id];
          if (prev == null || prev.score < 90) {
            hits[card.id] = KbSearchHit(
              card: card,
              matchedBy: 'concept',
              matchedAlias: name,
              score: 90,
            );
          }
        }
      }

      // 3) 正文匹配（标题 / 陈述 / 适用情节）
      if (rawQuery.trim().isNotEmpty) {
        final like = '%${rawQuery.trim()}%';
        final textRows = await query(
          '''
SELECT c.id FROM kb_cards c
JOIN kb_card_revisions r ON r.card_id = c.id AND r.revision = c.current_revision
WHERE c.status = 'published'
  AND (r.title LIKE ? OR r.statement LIKE ? OR COALESCE(r.applies,'') LIKE ? OR EXISTS (
  SELECT 1 FROM kb_card_evidence ce JOIN kb_passages p ON p.id=ce.passage_id
  JOIN kb_source_versions sv ON sv.id=p.source_version_id JOIN kb_sources src ON src.id=sv.source_id
  WHERE ce.card_id=c.id AND ce.revision=c.current_revision AND (src.title LIKE ? OR sv.authors LIKE ? OR sv.identifier LIKE ?)
))
  AND (? IS NULL OR c.kind=?) AND (? IS NULL OR r.region=?) AND (? IS NULL OR r.era=?)
LIMIT ?''',
          [
            like,
            like,
            like,
            like,
            like,
            like,
            kind,
            kind,
            region,
            region,
            era,
            era,
            limit,
          ],
        );
        for (final r in textRows) {
          final loaded = await card(r['id'] as String);
          if (loaded == null) continue;
          final prev = hits[loaded.id];
          if (prev == null || prev.score < 50) {
            hits[loaded.id] = KbSearchHit(
              card: loaded,
              matchedBy: 'fulltext',
              score: 50,
            );
          }
        }
      }
    }

    // 4) 过滤 + 重排
    var list = hits.values.where((h) {
      final c = h.card;
      if (kind != null && kind.isNotEmpty && c.kind != kind) return false;
      if (region != null && region.isNotEmpty && (c.region ?? '') != region) {
        return false;
      }
      if (era != null && era.isNotEmpty && (c.era ?? '') != era) return false;
      return true;
    }).toList();

    if (list.isEmpty && q.isEmpty) {
      // 无查询词时返回全部已发布卡片（浏览模式）
      final rows = await query(
        '''
SELECT c.id FROM kb_cards c JOIN kb_card_revisions r ON r.card_id=c.id AND r.revision=c.current_revision
WHERE c.status = 'published' AND (? IS NULL OR c.kind=?) AND (? IS NULL OR r.region=?) AND (? IS NULL OR r.era=?) ORDER BY c.kind, c.id LIMIT ?''',
        [kind, kind, region, region, era, era, limit],
      );
      for (final r in rows) {
        final loaded = await card(r['id'] as String);
        if (loaded == null) continue;
        if (kind != null && kind.isNotEmpty && loaded.kind != kind) continue;
        if (region != null &&
            region.isNotEmpty &&
            (loaded.region ?? '') != region) {
          continue;
        }
        if (era != null && era.isNotEmpty && (loaded.era ?? '') != era) {
          continue;
        }
        list.add(KbSearchHit(card: loaded, matchedBy: 'topic', score: 10));
      }
    }

    // 重排：分数优先，其次同一概念多卡时保持类型多样性
    list.sort((a, b) {
      final s = b.score.compareTo(a.score);
      if (s != 0) return s;
      return a.card.id.compareTo(b.card.id);
    });
    return list.take(limit).toList();
  }

  /// 某概念下的全部已发布卡片。
  Future<List<KbCard>> cardsOfConcept(String conceptId) async {
    final rows = await query(
      "SELECT id FROM kb_cards WHERE concept_id = ? AND status = 'published'",
      [conceptId],
    );
    final out = <KbCard>[];
    for (final r in rows) {
      final c = await card(r['id'] as String);
      if (c != null) out.add(c);
    }
    return out;
  }

  /// 读取一张卡（默认当前修订）。
  Future<KbCard?> card(String cardId, {int? revision}) async {
    final rows = await query(
      '''
SELECT c.id, c.kind, c.current_revision, c.status, c.concept_id,
       r.revision, r.title, r.statement, r.applies, r.limits, r.scope,
       r.view_type, r.region, r.era, r.reviewed_at, r.review_note,
       k.name AS concept_name
FROM kb_cards c
JOIN kb_card_revisions r ON r.card_id = c.id
  AND r.revision = COALESCE(?, c.current_revision)
LEFT JOIN kb_concepts k ON k.id = c.concept_id
WHERE c.id = ? AND c.status = 'published' ''',
      [revision, cardId],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;

    final evRows = await query(
      '''
SELECT e.passage_id, e.evidence_role, e.editor_note,
       p.locator, p.quote, p.summary, p.public_level, p.evidence_state,
       s.title AS source_title, s.kind AS source_kind,
       v.authors, v.issued, v.identifier, v.identifier_type, v.url,
       v.license, v.edition
FROM kb_card_evidence e
JOIN kb_passages p ON p.id = e.passage_id
JOIN kb_source_versions v ON v.id = p.source_version_id
JOIN kb_sources s ON s.id = v.source_id
WHERE e.card_id = ? AND e.revision = ?
ORDER BY CASE e.evidence_role WHEN 'support' THEN 0 WHEN 'background' THEN 1 ELSE 2 END''',
      [cardId, r['revision']],
    );

    return KbCard(
      id: r['id'] as String,
      revision: (r['revision'] as num).toInt(),
      kind: r['kind'] as String,
      title: r['title'] as String,
      statement: r['statement'] as String,
      applies: r['applies'] as String?,
      limits: r['limits'] as String?,
      scope: r['scope'] as String?,
      viewType: (r['view_type'] as String?) ?? 'background',
      region: r['region'] as String?,
      era: r['era'] as String?,
      reviewedAt: r['reviewed_at'] as String?,
      reviewNote: r['review_note'] as String?,
      conceptId: r['concept_id'] as String?,
      conceptName: r['concept_name'] as String?,
      evidences: evRows
          .map(
            (e) => KbEvidence(
              passageId: e['passage_id'] as String,
              role: e['evidence_role'] as String,
              locator: e['locator'] as String?,
              quote: e['quote'] as String?,
              summary: e['summary'] as String?,
              publicLevel: (e['public_level'] as String?) ?? 'summary',
              evidenceState: (e['evidence_state'] as String?) ?? 'category',
              editorNote: e['editor_note'] as String?,
              sourceTitle: e['source_title'] as String,
              sourceKind: e['source_kind'] as String,
              authors: e['authors'] as String?,
              issued: e['issued'] as String?,
              identifier: e['identifier'] as String?,
              identifierType: e['identifier_type'] as String?,
              url: e['url'] as String?,
              license: e['license'] as String?,
              edition: e['edition'] as String?,
            ),
          )
          .toList(),
    );
  }

  /// 一跳关系（§五 图谱浏览：首轮只做一次关系跳转）。
  Future<List<Map<String, Object?>>> relations(String conceptId) => query(
    '''
SELECT e.relation, e.to_id, e.rationale, e.card_id, k.name AS to_name, k.kind AS to_kind
FROM kb_edges e
LEFT JOIN kb_concepts k ON k.id = e.to_id
WHERE e.from_id = ?
ORDER BY e.relation, e.to_id''',
    [conceptId],
  );

  /// 全部概念（用于词表浏览）。
  Future<List<Map<String, Object?>>> concepts({String? kind}) async {
    if (kind == null || kind.isEmpty) {
      return query(
        'SELECT id, kind, name, name_trad, disambig FROM kb_concepts ORDER BY kind, name',
      );
    }
    return query(
      'SELECT id, kind, name, name_trad, disambig FROM kb_concepts WHERE kind = ? ORDER BY name',
      [kind],
    );
  }

  /// 可用的过滤维度（供界面生成筛选项）。
  Future<Map<String, List<String>>> facets() async {
    Future<List<String>> distinct(String sql) async {
      final rows = await query(sql);
      return rows.map((r) => r.values.first).whereType<String>().toList();
    }

    return {
      'kind': await distinct(
        "SELECT DISTINCT kind FROM kb_cards WHERE status='published' ORDER BY kind",
      ),
      'region': await distinct(
        "SELECT DISTINCT region FROM kb_card_revisions WHERE region IS NOT NULL ORDER BY region",
      ),
      'era': await distinct(
        "SELECT DISTINCT era FROM kb_card_revisions WHERE era IS NOT NULL ORDER BY era",
      ),
    };
  }

  /// 概览统计。
  Future<Map<String, int>> stats() async {
    Future<int> one(String sql) async =>
        ((await query(sql)).first.values.first as num).toInt();
    return {
      'concepts': await one('SELECT COUNT(*) FROM kb_concepts'),
      'cards': await one(
        "SELECT COUNT(*) FROM kb_cards WHERE status='published'",
      ),
      'sources': await one('SELECT COUNT(*) FROM kb_sources'),
      'passages': await one('SELECT COUNT(*) FROM kb_passages'),
      'edges': await one('SELECT COUNT(*) FROM kb_edges'),
    };
  }

  /// 清空（用于快照整体替换）。
  Future<void> wipe() async {
    for (final t in [
      'kb_edges',
      'kb_card_evidence',
      'kb_card_revisions',
      'kb_cards',
      'kb_passages',
      'kb_source_versions',
      'kb_sources',
      'kb_aliases',
      'kb_concepts',
    ]) {
      await run('DELETE FROM $t');
    }
  }

  /// Drift 在同一连接上串行执行事务，普通读取不会看到导入中的数据。
  Future<T> transaction<T>(Future<T> Function(KbDatabase) action) async {
    final tx = db.beginTransaction();
    await tx.ensureOpen(_KbUser());
    try {
      final value = await action(KbDatabase._(tx, path));
      await tx.send();
      return value;
    } catch (_) {
      await tx.rollback();
      rethrow;
    }
  }

  Future<void> close() => db.close();

  String get displayPath => path == null ? '(内存知识库)' : p.basename(path!);
}

class _KbUser extends QueryExecutorUser {
  @override
  int get schemaVersion => 0; // 版本由 kb_meta 管理

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

/// 便于调试：把知识库导出成 JSON。
String kbDump(List<KbCard> cards) =>
    jsonEncode(cards.map((c) => c.toJson()).toList());
