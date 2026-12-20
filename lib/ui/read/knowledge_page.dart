import 'personal_reading_page.dart';
import '../sculpture.dart';
import 'atlas.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show rootBundle, Clipboard, ClipboardData, MethodChannel;

import '../../core/theme.dart';
import '../../data/kb_database.dart';
import '../../data/kb_importer.dart';
import '../../services/app_scope.dart';
import '../common.dart';
import '../widgets.dart';
import 'concept_page.dart';
import 'read_with_knowledge_page.dart';

/// 知识库加载/导入的统一入口。
///
/// 方案 §十二：首次启动导入内置快照；之后若有新快照（服务器下发）则覆盖。
/// 加载失败时展示内置或缓存的已审版本，不阻塞其他功能。
class KnowledgeBootstrap {
  KnowledgeBootstrap._(this.kb);
  final KbDatabase kb;
  static final _scopes = Expando<KnowledgeBootstrap>();
  static KnowledgeBootstrap forScope(AppScope scope) =>
      _scopes[scope] ??= KnowledgeBootstrap._(scope.kb);

  Future<void>? _loading;
  String? _version;
  String? _error;

  String? get version => _version;
  String? get error => _error;

  /// 确保知识库有数据（内置快照导入一次）。
  Future<void> ensureLoaded() async {
    if (_version != null) return;
    final load = _loading ??= _load();
    try {
      await load;
    } finally {
      if (identical(_loading, load)) _loading = null;
    }
  }

  Future<void> _load() async {
    _error = null;
    try {
      final stats = await kb.stats();
      if ((stats['concepts'] ?? 0) > 0) {
        final rows = await kb.query(
          "SELECT value FROM kb_meta WHERE key = 'kb_version'",
        );
        _version = rows.isEmpty ? null : rows.first['value'] as String?;
        kb.releaseVersion = _version;
        // 内置图谱升级，同时保留原有卡片编号和个人收藏。线上版本仍按发布编号管理。
        if ((_version == null || _version!.compareTo('2026.12.17-b') < 0) &&
            await kb.installedReleaseNumber() == 0) {
          final upgraded = await reloadFromAsset();
          if (!upgraded.ok) _error = upgraded.error;
        }
        return;
      }
      final raw = await rootBundle.loadString('assets/kb/kb_snapshot.json');
      final r = await KbImporter(kb).importFromJson(raw);
      if (r.ok) {
        _version = r.version;
      } else {
        _error = r.error;
      }
    } catch (e) {
      _error = '$e';
    }
  }

  /// 供设置页手动重载内置快照。
  Future<KbImportResult> reloadFromAsset() async {
    final raw = await rootBundle.loadString('assets/kb/kb_snapshot.json');
    final r = await KbImporter(kb).importFromJson(raw);
    if (r.ok) _version = r.version;
    return r;
  }

  void reset() {
    _loading = null;
    _version = null;
    _error = null;
  }

  void useReleasedVersion(String version) {
    _version = version;
    _error = null;
  }
}

/// 知识图谱首页：按意象检索公开资料。
///
/// 方案 §五：读梦首页提供「我的梦」和「知识图谱」两个入口。
/// 本页是「知识图谱」入口，支持无账号浏览。
class KnowledgePage extends StatefulWidget {
  const KnowledgePage({super.key});

  @override
  State<KnowledgePage> createState() => _KnowledgePageState();
}

class _KnowledgePageState extends State<KnowledgePage> {
  late final slf = AppScope.of(context);
  final TextEditingController _query = TextEditingController();
  bool _loading = true;
  String? _error;
  List<KbSearchHit> _hits = const [];
  Map<String, List<String>> _facets = const {};
  String? _kindFilter, _topic;
  Map<String, int> _counts = {};
  static const _topics = {
    'image': '意象',
    'plot': '情节',
    'role': '人物角色',
    'place': '地点',
    'action': '动作',
    'sensation': '身体感受',
    'emotion': '情绪',
  };
  int _conceptCount = 0;
  int _cardCount = 0;
  int _sequence = 0, _visible = 12;
  bool _saved = false;
  Set<String> _marks = {};
  Future<void> _mark(String id) async {
    await slf.settings.markCard(id, !_marks.contains(id));
    if (mounted) await _search(_query.text);
  }

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    await KnowledgeBootstrap.forScope(slf).ensureLoaded();
    if (!mounted) return;
    await _search('');
    final kb = slf.kb;
    final facets = await kb.facets();
    final stats = await kb.stats();
    final topics = await kb.query(
      'SELECT kind,COUNT(*) AS n FROM kb_concepts GROUP BY kind',
    );
    if (!mounted) return;
    setState(() {
      _facets = facets;
      _counts = {for (final x in topics) x['kind'] as String: x['n'] as int};
      _conceptCount = stats['concepts'] ?? 0;
      _cardCount = stats['cards'] ?? 0;
      _loading = false;
      _error = KnowledgeBootstrap.forScope(slf).error;
    });
  }

  Future<void> _search(String q) async {
    final kb = slf.kb;
    final id = ++_sequence;
    final marks = await slf.settings.bookmarkedCards();
    if (!mounted || id != _sequence) return;
    final hits = await kb.search(
      q.trim(),
      kind: _kindFilter,
      topic: _topic,
      limit: _cardCount > 0 ? _cardCount : 500,
    );
    if (!mounted || id != _sequence) return;
    setState(() {
      _marks = marks;
      _hits = _saved
          ? hits.where((h) => marks.contains(h.card.id)).toList()
          : hits;
      _visible = 12;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DreamColors.night,
      appBar: StudioBar(
        Relic.orbit,
        title: const Text('知识图谱', style: DreamType.pageTitle),
        backgroundColor: DreamColors.night,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$_conceptCount 个词条 · $_cardCount 张卡',
                  style: DreamType.small,
                ),
              ),
              TextButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const Atlas()),
                ),
                icon: const Icon(Icons.hub_outlined, size: 17),
                label: const Text('意象关系图'),
              ),
            ],
          ),
          TextField(
            controller: _query,
            onSubmitted: (v) => _search(v),
            onChanged: _search,
            decoration: InputDecoration(
              hintText: '搜索意象、情节或书名',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _query.clear();
                        _search('');
                      },
                    ),
            ),
          ),
          const SizedBox(height: 10),
          if (_counts.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: PopupMenuButton<String>(
                    tooltip: '选择主题',
                    initialValue: _topic ?? 'all',
                    onSelected: (k) {
                      setState(() => _topic = k == 'all' ? null : k);
                      _search(_query.text);
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'all', child: Text('全部主题')),
                      for (final entry in _topics.entries)
                        if (_counts.containsKey(entry.key))
                          PopupMenuItem(
                            value: entry.key,
                            child: Text(
                              '${entry.value}   ${_counts[entry.key]}',
                            ),
                          ),
                    ],
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: _topic == null
                            ? DreamColors.raised
                            : DreamColors.sage,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _topics[_topic] ?? '全部主题',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14),
                            ),
                          ),
                          const Icon(Icons.expand_more, size: 18),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),

                Expanded(
                  child: PopupMenuButton<String>(
                    tooltip: '按资料类型浏览',
                    initialValue: _kindFilter ?? 'all',
                    onSelected: (value) {
                      setState(
                        () => _kindFilter = value == 'all' ? null : value,
                      );
                      _search(_query.text);
                    },
                    itemBuilder: (_) => [
                      for (final key in [
                        'all',
                        if ((_facets['kind'] ?? []).contains('reflection')) ...[
                          'guide',
                          'practice',
                        ],
                        ...?_facets['kind']?.where((k) => k != 'reflection'),
                      ])
                        PopupMenuItem(value: key, child: Text(_kindLabel(key))),
                    ],
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: DreamColors.raised,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _kindFilter == null
                                  ? '全部类型'
                                  : _kindLabel(_kindFilter!),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14),
                            ),
                          ),
                          const Icon(Icons.expand_more, size: 18),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: '只看收藏（${_marks.length}）',
                  icon: Icon(
                    _saved
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_outline_rounded,
                    color: _saved ? DreamColors.dream : DreamColors.moon,
                  ),
                  onPressed: () {
                    setState(() => _saved = !_saved);
                    _search(_query.text);
                  },
                ),
              ],
            ),
            if (_kindFilter != null || _topic != null || _saved)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _saved ? '只看收藏 · ${_marks.length} 张' : '已按条件筛选',
                      style: DreamType.small,
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _kindFilter = null;
                        _topic = null;
                        _saved = false;
                      });
                      _search(_query.text);
                    },
                    child: const Text('清除筛选'),
                  ),
                ],
              ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: InlineHint('知识库加载提示：$_error'),
            ),
          if (_loading)
            const LoadingBox(height: 200)
          else if (_hits.isEmpty)
            _EmptyKnowledge(block: _emptyNotice())
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text('找到 ${_hits.length} 张卡片', style: DreamType.small),
                ),
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ConceptListPage()),
                  ),
                  icon: const Icon(Icons.hub_outlined, size: 16),
                  label: const Text('全部词条'),
                ),
              ],
            ),
            for (final h in _hits.take(_visible)) ...[
              KbCardTile(
                hit: h,
                saved: _marks.contains(h.card.id),
                onSave: () => _mark(h.card.id),
              ),
              const SizedBox(height: 10),
            ],
            if (_hits.length > _visible)
              OutlinedButton(
                onPressed: () => setState(() => _visible += 12),
                child: Text('继续浏览 · 还有 ${_hits.length - _visible} 张'),
              ),
          ],
          const SizedBox(height: 20),
          const InlineHint(
            '资料卡只提供可以核对的线索。同一现象在不同来源里可能有不同说法，'
            '卡片会把它们并列显示，由你自己判断。',
          ),
          if (_conceptCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '离线可读 · $_conceptCount 个词条 · $_cardCount 张资料卡',
                style: DreamType.small.copyWith(fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }

  static String _kindLabel(String kind) => switch (kind) {
    'science' => '睡眠研究',
    'psych_history' => '心理学',
    'dream_book' => '古籍梦书',
    'religion_lit' => '宗教、文学与民族志',
    'astrology' => '星座文化',
    'all' => '全部资料类型',
    'guide' => '情境解读',
    'practice' => '自我提问',
    'personal' => '个人记录',
    _ => kind,
  };

  /// 空结果的三态提示（方案要求：空库、没网络、无匹配分别反馈）。
  DreamNoticeLike _emptyNotice() {
    if (_saved) {
      return const DreamNoticeLike(
        title: '没有匹配的收藏',
        body: '调整搜索条件，或关闭收藏筛选，点卡片右侧的书签保存。',
        icon: Icons.bookmark_border,
      );
    }
    if (_conceptCount == 0) {
      return const DreamNoticeLike(
        title: '知识库还没有内容',
        body: '内置资料尚未载入。稍后再试，或在「我的」里重新载入知识库。',
        icon: Icons.info_outline,
      );
    }
    if (_query.text.trim().isNotEmpty) {
      return DreamNoticeLike(
        title: '没有匹配的资料',
        body:
            '「${_query.text.trim()}」暂时没有收录。'
            '可以尝试更短的词，或清除筛选。',
        icon: Icons.search_off,
      );
    }
    return const DreamNoticeLike(
      title: '这个类别暂时没有资料',
      body: '该筛选条件下还没有可核验的来源。可以切换到其他类型。',
      icon: Icons.hourglass_empty,
    );
  }
}

/// 空状态展示（不依赖 DreamNotice 编号体系）。
class _EmptyKnowledge extends StatelessWidget {
  const _EmptyKnowledge({required this.block});

  final DreamNoticeLike block;

  @override
  Widget build(BuildContext context) {
    return DCard(
      child: Column(
        children: [
          Icon(block.icon, size: 32, color: DreamColors.textDim),
          const SizedBox(height: 10),
          Text(
            block.title,
            style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(block.body, style: DreamType.small, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

/// 简化的提示块（避免依赖 DreamNotice 编号体系）。
class DreamNoticeLike {
  const DreamNoticeLike({
    required this.title,
    required this.body,
    this.icon = Icons.info_outline,
  });

  final String title;
  final String body;
  final IconData icon;
}

/// 单张资料卡在列表中的样子。
class KbCardTile extends StatelessWidget {
  const KbCardTile({
    super.key,
    required this.hit,
    this.saved = false,
    this.onSave,
  });
  final bool saved;
  final VoidCallback? onSave;

  final KbSearchHit hit;

  @override
  Widget build(BuildContext context) {
    final c = hit.card;
    return DCard(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => KnowledgeCardPage(cardId: c.id)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  c.title,
                  style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              if (onSave != null)
                IconButton(
                  onPressed: onSave,
                  tooltip: saved ? '取消收藏' : '收藏卡片',
                  icon: Icon(
                    saved ? Icons.bookmark : Icons.bookmark_border,
                    color: saved ? DreamColors.gold : DreamColors.textDim,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            c.statement,
            style: DreamType.small,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DPill(c.kindLabel, color: _kindColor(c.kind)),
              _evidenceBadge(c),
              DPill(c.viewLabel, color: DreamColors.textDim, dense: true),

              if (hit.matchedBy != 'topic')
                Text(
                  '匹配${hit.matchedLabel}',
                  style: DreamType.small.copyWith(fontSize: 11),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static Color _kindColor(String kind) => switch (kind) {
    'science' => DreamColors.moon,
    'psych_history' => DreamColors.dream,
    'dream_book' => DreamColors.warning,
    _ => DreamColors.textDim,
  };

  /// 取证状态角标（补订版要求：目录级信息要能看出只能作线索）。
  static Widget _evidenceBadge(KbCard c) {
    final canCite = c.canSupportAiClaim;
    return DPill(
      c.evidenceLabel,
      color: canCite ? DreamColors.success : DreamColors.warning,
      dense: true,
    );
  }
}

/// 资料卡详情页：一句陈述、出处、原文位置、适用范围、局限。
class KnowledgeCardPage extends StatefulWidget {
  const KnowledgeCardPage({super.key, required this.cardId, this.revision});

  final String cardId;
  final int? revision;

  @override
  State<KnowledgeCardPage> createState() => _KnowledgeCardPageState();
}

class _KnowledgeCardPageState extends State<KnowledgeCardPage> {
  late final slf = AppScope.of(context);
  KbCard? _card;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await slf.kb.card(widget.cardId, revision: widget.revision);
    if (!mounted) return;
    setState(() {
      _card = c;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = _card;
    return Scaffold(
      appBar: StudioBar(
        Relic.orbit,
        title: const Text('资料卡', style: DreamType.pageTitle),
        backgroundColor: DreamColors.night,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : c == null
          ? const Center(child: Text('这张资料卡不存在或已撤回'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              children: [
                Text(c.title, style: DreamType.pageTitle),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    DPill(c.kindLabel, color: KbCardTile._kindColor(c.kind)),
                    DPill(c.viewLabel, color: DreamColors.textDim),
                    DPill(
                      c.evidenceLabel,
                      color: c.canSupportAiClaim
                          ? DreamColors.success
                          : DreamColors.warning,
                    ),
                    if (c.era != null)
                      DPill(c.era!, color: DreamColors.textDim, dense: true),
                    Text(
                      '修订 ${c.revision}',
                      style: DreamType.small.copyWith(fontSize: 11),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                DCard(
                  child: Text(
                    c.isGuide
                        ? c.statement.replaceFirst('。', '。\n\n')
                        : c.statement,
                    style: DreamType.body,
                  ),
                ),
                if (c.conceptId != null) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ConceptPage(
                          conceptId: c.conceptId!,
                          conceptName: c.conceptName,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.auto_stories_outlined, size: 18),
                    label: Text('查看「${c.conceptName}」的全部视角与关联'),
                  ),
                ],
                if (!c.isGuide && (c.applies ?? '').isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const SectionTitle('什么时候可以看这条'),
                  Text(c.applies!, style: DreamType.small),
                ],
                if ((c.scope ?? '').isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text('范围：${c.scope}', style: DreamType.small),
                ],
                if ((c.limits ?? '').isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const SectionTitle('局限与注意'),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: DreamColors.raised,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(c.limits!, style: DreamType.small),
                  ),
                ],
                const SizedBox(height: 18),
                if (c.evidenceState != 'category') ...[
                  ReadingEntry(pinned: c.id),
                  const SizedBox(height: 12),
                ],
                if (c.canSupportAiClaim) ...[
                  SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              ReadWithKnowledgePage(cardIds: [c.id]),
                        ),
                      ),
                      icon: const Icon(Icons.auto_awesome, size: 18),
                      label: const Text('用这些资料帮我读梦'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '会把你勾选的个人记录和这张资料卡一起交给模型；'
                    '结果只引用已核验的原文资料。',
                    style: DreamType.small.copyWith(fontSize: 11),
                  ),
                  const SizedBox(height: 18),
                ],
                SectionTitle('出处（${c.evidences.length}）'),
                for (final e in c.evidences) ...[
                  _EvidenceTile(evidence: e, summary: c.statement),
                  const SizedBox(height: 8),
                ],
                if (!c.canSupportAiClaim) ...[
                  const SizedBox(height: 6),
                  InlineHint(
                    c.evidenceState == 'category'
                        ? '仅作查找线索，不发给模型。'
                        : '个性化解梦只用此卡启发问题，不作为结论依据。',
                  ),
                ],
                const SizedBox(height: 18),
                if ((c.reviewNote ?? '').isNotEmpty)
                  InlineHint('审核记录：${c.reviewNote}'),
              ],
            ),
    );
  }
}

/// 一条出处（含原文位置、规范链接、许可）。
class _EvidenceTile extends StatelessWidget {
  const _EvidenceTile({required this.evidence, required this.summary});
  final String summary;

  final KbEvidence evidence;

  @override
  Widget build(BuildContext context) {
    final e = evidence;
    return DCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  e.sourceTitle,
                  style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              DPill(
                e.roleLabel,
                color: e.role == 'support'
                    ? DreamColors.success
                    : DreamColors.textDim,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 6),
          if ((e.authors ?? '').isNotEmpty)
            Text(e.authors!, style: DreamType.small),
          if ((e.edition ?? '').isNotEmpty)
            Text(e.edition!, style: DreamType.small),
          if ((e.issued ?? '').isNotEmpty)
            Text('年份：${e.issued}', style: DreamType.small),
          if ((e.locator ?? '').isNotEmpty)
            Text('位置：${e.locator}', style: DreamType.small),
          if (e.identifier != null && e.identifier!.isNotEmpty)
            SelectableText(
              '${e.identifierType?.toUpperCase() ?? '标识'}：${e.identifier}',
              style: DreamType.small.copyWith(fontSize: 11),
            ),
          if ((e.quote ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: DreamColors.raised,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                e.quote!.length > 420
                    ? '${e.quote!.substring(0, 420)}…'
                    : e.quote!,
                style: DreamType.small.copyWith(height: 1.6),
              ),
            ),
          ] else if ((e.summary ?? '').isNotEmpty && e.summary != summary) ...[
            const SizedBox(height: 8),
            Text(e.summary!, style: DreamType.small),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              DPill(
                e.evidenceLabel,
                color: e.evidenceState == 'verbatim'
                    ? DreamColors.success
                    : DreamColors.warning,
                dense: true,
              ),
              if ((e.canonicalUrl ?? '').isNotEmpty)
                Builder(
                  builder: (context) {
                    final url = e.canonicalUrl!;
                    final uri = Uri.tryParse(url);
                    return Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (uri != null &&
                            uri.scheme == 'https' &&
                            uri.host.isNotEmpty)
                          TextButton.icon(
                            icon: const Icon(Icons.open_in_new, size: 16),
                            label: Text('查看出处 · ${uri.host}'),
                            onPressed: () async {
                              bool opened = false;
                              try {
                                opened =
                                    await const MethodChannel(
                                      'cn.dreamarchive.dream_archive/app_info',
                                    ).invokeMethod<bool>('openSource', {
                                      'url': url,
                                    }) ??
                                    false;
                              } catch (_) {}
                              if (!opened && context.mounted) {
                                Crumbs.show(context, '无法打开链接，可复制网址后查看');
                              }
                            },
                          ),
                        IconButton(
                          tooltip: '复制来源网址',
                          icon: const Icon(Icons.copy_outlined, size: 18),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: url));
                            if (context.mounted) {
                              Crumbs.show(context, '已复制来源网址');
                            }
                          },
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 供 JSON 调试用的导出（不改动库）。
String kbDebugJson(KbCard c) => jsonEncode(c.toJson());

/// 按七类概念浏览（方案 §二：意象/动作/角色/地点/感受/情绪/情节）。
class ConceptListPage extends StatefulWidget {
  const ConceptListPage({super.key});

  @override
  State<ConceptListPage> createState() => _ConceptListPageState();
}

class _ConceptListPageState extends State<ConceptListPage> {
  late final slf = AppScope.of(context);
  bool _loading = true;
  final Map<String, List<Map<String, Object?>>> _byKind = {};

  static const _order = [
    'image',
    'action',
    'plot',
    'role',
    'place',
    'sensation',
    'emotion',
  ];

  static String _kindLabel(String k) => switch (k) {
    'image' => '意象',
    'action' => '动作',
    'plot' => '情节',
    'role' => '人物角色',
    'place' => '地点',
    'sensation' => '身体感受',
    'emotion' => '情绪',
    _ => k,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await slf.kb.concepts();
    if (!mounted) return;
    final map = <String, List<Map<String, Object?>>>{};
    for (final r in rows) {
      map.putIfAbsent(r['kind'] as String, () => []).add(r);
    }
    setState(() {
      _byKind
        ..clear()
        ..addAll(map);
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final kinds = _order.where(_byKind.containsKey).toList()
      ..addAll(_byKind.keys.where((k) => !_order.contains(k)));
    return Scaffold(
      appBar: StudioBar(
        Relic.orbit,
        title: const Text('全部词条', style: DreamType.pageTitle),
        backgroundColor: DreamColors.night,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              children: [
                for (final k in kinds) ...[
                  SectionTitle('${_kindLabel(k)}（${_byKind[k]!.length}）'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in _byKind[k]!)
                        ActionChip(
                          label: Text(c['name'] as String),
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ConceptPage(
                                conceptId: c['id'] as String,
                                conceptName: c['name'] as String,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                ],
              ],
            ),
    );
  }
}
