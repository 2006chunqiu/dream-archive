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

  bool get isGuide => kind == 'reflection' && id.startsWith('guide_');

  /// 资料类型的展示名（§五 关系与卡片的版本一起发布）。
  String get kindLabel => switch (kind) {
    'science' => '睡眠与梦境科学',
    'psych_history' => '心理学与思想史',
    'dream_book' => '民俗与历史梦书',
    'religion_lit' => '宗教、文学与民族志',
    'astrology' => '星座与象征传统',
    'reflection' => isGuide ? '情境解读' : '自我提问',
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

  String get evidenceLabel => isGuide
      ? '个人联想'
      : kind == 'reflection'
      ? '原创练习'
      : kind == 'science' && evidenceState == 'description'
      ? '摘要导读'
      : switch (evidenceState) {
          'verbatim' => '原文已核',
          'description' => '背景资料',
          _ => '仅目录已核',
        };

  /// 视角类型（回答时用于分组：科学背景 / 历史理论 / 文化观点）。
  String get viewLabel => isGuide
      ? 'AI 辅助编写'
      : kind == 'reflection'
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

  String get evidenceLabel => passageId.startsWith('pas_guide_')
      ? '个人联想'
      : sourceKind == 'reflection'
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
    'source' => '出处',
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

  /// 同时按情节、资料来源和卡片正文查找，先筛选再取前 N 项。
  Future<List<KbSearchHit>> search(
    String rawQuery, {
    String? kind,
    String? region,
    String? era,
    String? topic,
    int limit = 40,
  }) async {
    if (limit <= 0) return [];
    final q = normalize(rawQuery).replaceAll(RegExp(r'[，。！？、,.!?「」“”]'), '');
    if (q.isEmpty && rawQuery.trim().isNotEmpty) return [];
    final filter = <String>["c.status='published'"];
    final args = <Object?>[];
    void eq(String column, String? value) {
      if (value == null || value.isEmpty) return;
      filter.add('$column=?');
      args.add(value);
    }

    eq('k.kind', topic);
    eq('r.era', era);
    eq('r.region', region);
    if (kind == 'guide' || kind == 'practice') {
      eq('c.kind', 'reflection');
      filter.add("substr(c.id,1,6) ${kind == 'guide' ? '=' : '<>'} 'guide_'");
    } else {
      eq('c.kind', kind);
    }
    final aliases = <String, ({String text, int score})>{};
    final textIds = <String>{};
    if (q.isNotEmpty) {
      // 比较完整别名的长度，避免“被追”挤掉“被追却不害怕”。
      final rows = await query(
        '''
SELECT a.concept_id,a.alias,a.alias_norm,k.name,k.name_trad
FROM kb_aliases a JOIN kb_concepts k ON k.id=a.concept_id
WHERE instr(?,a.alias_norm)>0 AND a.alias_norm<>'' ''',
        [q],
      );
      for (final r in rows) {
        final term = r['alias_norm'] as String;
        final id = r['concept_id'] as String;
        final main = term == r['name'] || term == r['name_trad'];
        final score =
            (term == q ? 100 : 70 + term.length.clamp(1, 20).toInt()) +
            (main ? 1 : 0);
        if (score > (aliases[id]?.score ?? 0)) {
          aliases[id] = (text: r['alias'] as String, score: score);
        }
      }
      // 衔接口语中的插入语，保留反转情节，避免单独的“害怕”盖过否定。
      if (RegExp(r'(被.{0,6}追|追我|追著我|追着我).{0,12}(不怕|不害怕|没有害怕|沒有害怕|沒覺得害怕|没觉得害怕)')
          .hasMatch(q)) {
        aliases['chaseplay'] = (text: '被追却不害怕', score: 97);
      }
      if (RegExp(
        r'(考[試试]|考[場场]|[趕赶]考).{0,8}([遲迟]到|[來来]不及).{0,9}(?<![没沒未不])([趕赶]上|及[時时]到|[準准][時时]到)',
      ).hasMatch(q)) {
        aliases['catchup'] = (text: '考试迟到但赶上了', score: 97);
      }
      // 不把 % 和 _ 当作通配符，也不把用户输入拼进 SQL。
      final sources = await query(
        '''
SELECT DISTINCT c.id FROM kb_cards c
JOIN kb_card_evidence e ON e.card_id=c.id AND e.revision=c.current_revision
JOIN kb_passages p ON p.id=e.passage_id
JOIN kb_source_versions v ON v.id=p.source_version_id
JOIN kb_sources s ON s.id=v.source_id
WHERE instr(lower(replace(s.title||' '||COALESCE(s.institution,'')||' '||
 COALESCE(v.authors,'')||' '||COALESCE(v.identifier,'')||' '||
 COALESCE(p.locator,''),' ','')),?)>0''',
        [normalize(rawQuery)],
      );
      textIds.addAll(sources.map((r) => r['id'] as String));
    }
    final rows = await query(
      '$_currentCards WHERE ${filter.join(" AND ")}',
      args,
    );
    // 首页优先展示有多个资料视角的词条，便于从情境解读跳转到原文。
    final laneCount = <Object?, Set<String>>{};
    if (q.isEmpty) {
      for (final r in rows) {
        if ((r['id'] as String).startsWith('card_catalog_')) continue;
        (laneCount[r['concept_id']] ??= <String>{}).add(r['kind'] as String);
      }
    }
    final matches =
        <
          ({
            Map<String, Object?> row,
            int score,
            String? alias,
            String via,
            int priority,
          })
        >[];
    for (final row in rows) {
      final id = row['id'] as String;
      final found = aliases[row['concept_id']];
      final name = row['concept_name'] as String? ?? '';
      final title = row['title'] as String;
      int score = 10;
      String via = 'topic';
      String? alias;
      if (q.isNotEmpty) {
        if (found != null) {
          score = found.score;
          alias = found.text;
          via = 'alias';
        } else if (name.contains(q) ||
            (row['name_trad'] as String? ?? '').contains(q)) {
          score = 65;
          alias = name;
          via = 'concept';
        } else if (normalize(title).contains(q)) {
          via = 'fulltext';
          score = 60;
        } else if (textIds.contains(id)) {
          via = 'source';
          score = 60;
        } else if (normalize(row['statement'] as String).contains(q) ||
            normalize(row['applies'] as String? ?? '').contains(q)) {
          via = 'fulltext';
          score = 50;
        } else {
          continue;
        }
      }
      // 目录仅作检索线索。可读的资料导读优先，即使书名出现在目录标题中。
      if (id.startsWith('card_catalog_') && q.isNotEmpty) score = 5;
      if (q.isEmpty && id.startsWith('guide_')) {
        score += laneCount[row['concept_id']]?.length ?? 0;
      }
      final priority = id.startsWith('guide_')
          ? 0
          : id.startsWith('card_catalog_')
          ? 3
          : row['kind'] == 'reflection'
          ? 2
          : 1;
      matches.add((
        row: row,
        score: score,
        alias: alias,
        via: via,
        priority: priority,
      ));
    }
    matches.sort((a, b) {
      final delta = b.score.compareTo(a.score);
      if (delta != 0) return delta;
      final rank = a.priority.compareTo(b.priority);
      if (rank != 0) return rank;
      return (a.row['id'] as String).compareTo(b.row['id'] as String);
    });
    final top = matches.take(limit).toList();
    final out = <KbSearchHit>[];
    // 一批读取当前修订的出处，避免浏览大量卡片时逐张往返数据库。
    for (int i = 0; i < top.length; i += 400) {
      final batch = top.skip(i).take(400);
      final ids = batch.map((m) => m.row['id']).toList();
      final placeholders = List.filled(ids.length, '?').join(',');
      final evidence = await query(
        '''$_evidence
        JOIN kb_cards c ON c.id=e.card_id AND c.current_revision=e.revision
        WHERE e.card_id IN ($placeholders)
        ORDER BY CASE e.evidence_role WHEN 'support' THEN 0 WHEN 'background' THEN 1 ELSE 2 END''',
        ids,
      );
      final byId = <String, List<Map<String, Object?>>>{};
      for (final e in evidence) {
        (byId[e['card_id'] as String] ??= []).add(e);
      }
      for (final m in batch) {
        out.add(
          KbSearchHit(
            card: _decode(m.row, byId[m.row['id']] ?? []),
            matchedBy: m.via,
            matchedAlias: m.alias,
            score: m.score,
          ),
        );
      }
    }
    return out;
  }

  /// 某概念下的全部已发布卡片。
  Future<List<KbCard>> cardsOfConcept(String conceptId) async {
    final rows = await query(
      "SELECT id FROM kb_cards WHERE concept_id = ? AND status = 'published' ORDER BY CASE WHEN substr(id,1,6)='guide_' THEN 0 WHEN substr(id,1,13)='card_catalog_' THEN 3 WHEN kind='reflection' THEN 2 ELSE 1 END,id",
      [conceptId],
    );
    final out = <KbCard>[];
    for (final r in rows) {
      final c = await card(r['id'] as String);
      if (c != null) out.add(c);
    }
    return out;
  }

  static const _currentCards =
      '''SELECT c.id, c.kind, c.current_revision, c.status, c.concept_id,
       r.revision, r.title, r.statement, r.applies, r.limits, r.scope,
       r.view_type, r.region, r.era, r.reviewed_at, r.review_note,
       k.name AS concept_name,k.name_trad
FROM kb_cards c
JOIN kb_card_revisions r ON r.card_id = c.id
  AND r.revision = c.current_revision
LEFT JOIN kb_concepts k ON k.id = c.concept_id
''';
  static const _evidence =
      '''SELECT e.card_id,e.passage_id, e.evidence_role, e.editor_note,
       p.locator, p.quote, p.summary, p.public_level, p.evidence_state,
       s.title AS source_title, s.kind AS source_kind,
       v.authors, v.issued, v.identifier, v.identifier_type, v.url,
       v.license, v.edition
FROM kb_card_evidence e
JOIN kb_passages p ON p.id = e.passage_id
JOIN kb_source_versions v ON v.id = p.source_version_id
JOIN kb_sources s ON s.id = v.source_id
''';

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
$_evidence
WHERE e.card_id = ? AND e.revision = ?
ORDER BY CASE e.evidence_role WHEN 'support' THEN 0 WHEN 'background' THEN 1 ELSE 2 END''',
      [cardId, r['revision']],
    );

    return _decode(r, evRows);
  }

  KbCard _decode(Map<String, Object?> r, List<Map<String, Object?>> evRows) {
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
