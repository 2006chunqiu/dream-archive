import 'personal_reading_page.dart';
import 'reading_examples.dart';
import '../record/draft_flow.dart' show ensureConsent;
import '../demo_tour.dart';
import 'profile_page.dart';
import '../sculpture.dart';

import 'package:flutter/material.dart';

import '../../ai/errors.dart';
import '../../ai/observation_service.dart';
import '../../ai/safety.dart';
import '../../ai/validation.dart';
import '../../core/models.dart';
import '../../core/notices.dart';
import '../../core/theme.dart';
import '../../core/time.dart';
import '../../services/app_scope.dart';
import '../../data/kb_database.dart';
import '../common.dart';
import '../library/dream_detail.dart';
import '../library/stats_page.dart';
import '../widgets.dart';
import 'concept_page.dart';
import 'knowledge_page.dart';

/// S18 象征词典：个人意象词条与次数（F3.1）。
class ReadPage extends StatefulWidget {
  const ReadPage({super.key});

  @override
  State<ReadPage> createState() => _ReadPageState();
}

class _ReadPageState extends State<ReadPage> {
  late final AppScope slf = AppScope.of(context);
  List<SymbolStat> _symbols = const [];
  Map<int, int> _recent = const {};
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
    slf.queueVersion.addListener(_load);
    // 示例展示模式切换（梦库里的开关）后，读梦页的统计口径要跟着变。
    slf.state.addListener(_onStateChanged);
  }

  void _onStateChanged() {
    if (!mounted) return;
    _load();
  }

  @override
  void dispose() {
    slf.queueVersion.removeListener(_load);
    slf.state.removeListener(_onStateChanged);
    super.dispose();
  }

  Future<void> _load() async {
    // 与梦库保持一致：示例展示模式下，词条统计也把示例梦计入，
    // 否则用户载入示例后读梦页会显示“样本不足：0 场”。
    final include = slf.state.sampleMode;
    final symbols = await slf.symbols.list(includeSample: include);
    final recent = <int, int>{};
    for (final s in symbols) {
      recent[s.symbolId] = await slf.symbols.countWithin(
        s.symbolId,
        30,
        includeSample: include,
      );
    }
    if (!mounted) return;
    setState(() {
      _symbols = symbols;
      _recent = recent;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _query.trim().isEmpty
        ? _symbols
        : _symbols.where((s) => s.name.contains(_query.trim())).toList();
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 14, 18, 4),
            child: GalleryTitle('读梦', '从一条线索出发', Relic.orbit),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
                backgroundColor: DreamColors.moon,
                shape: const StadiumBorder(),
              ),
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const ReadingPicker())),
              icon: const Icon(Icons.auto_awesome_outlined, size: 20),
              label: const Text('AI 个性化解梦'),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 14, 18, 0),
            child: ProfileEntry(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const KnowledgePage()),
                    ),
                    icon: const Icon(Icons.hub_outlined, size: 19),
                    label: const Text('知识图谱'),
                  ),
                ),
                Container(width: 1, height: 16, color: DreamColors.hairline),
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const StatsPage()),
                    ),
                    icon: const Icon(Icons.insights_outlined, size: 19),
                    label: const Text('统计'),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              children: [
                const Divider(),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.menu_book_outlined,
                    color: DreamColors.gold,
                    size: 21,
                  ),
                  title: const Text('解梦示例', style: DreamType.body),
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ReadingExamples(),
                        ),
                      ),
                      child: const Text('DeepSeek 实测回放 · 林屿的梦'),
                    ),
                    if (slf.isDemo) const DemoTour(),
                  ],
                ),
                const Divider(),
                const SizedBox(height: 16),
                SectionTitle(
                  '我的意象',
                  trailing: Text(
                    '${_symbols.length} 个',
                    style: DreamType.small,
                  ),
                ),
              ],
            ),
          ),
          if (_symbols.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(
                  hintText: '筛选意象',
                  prefixIcon: Icon(Icons.filter_alt_outlined),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (slf.state.sampleMode)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: InlineHint('当前包含示例梦的意象统计；示例梦不计入个人统计与观察生成。'),
            ),
          if (slf.state.sampleMode) const SizedBox(height: 12),
          if (_loading)
            const LoadingBox(height: 240)
          else if (_symbols.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: const InlineHint('整理第一场梦后，这里会列出出现过的意象和原话。'),
            )
          else if (filtered.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: InlineHint('没有匹配的意象，换个词试试。'),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  for (final s in filtered) ...[
                    _SymbolTile(
                      symbol: s,
                      recent: _recent[s.symbolId] ?? 0,
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                SymbolEntryPage(symbolId: s.symbolId),
                          ),
                        );
                        _load();
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SymbolTile extends StatelessWidget {
  const _SymbolTile({
    required this.symbol,
    required this.recent,
    required this.onTap,
  });
  final SymbolStat symbol;
  final int recent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final share =
        symbol.dreamCount / (symbol.totalDreams == 0 ? 1 : symbol.totalDreams);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            symbol.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DreamType.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Text(symbol.kindEnum.label, style: DreamType.small),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '出现 ${symbol.dreamCount} 场  ·  近 30 天 $recent 场',
                      style: DreamType.small,
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 68,
                child: LinearProgressIndicator(
                  value: share.clamp(0.0, 1.0),
                  minHeight: 5,
                  color: DreamColors.moon,
                  borderRadius: BorderRadius.circular(8),
                  semanticsLabel: '占全部 ${symbol.totalDreams} 场梦的比例',
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right_rounded,
                color: DreamColors.textDim,
                size: 19,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// S19 象征词条：统计、来源原话、观察；生成时通过引用校验。
class SymbolEntryPage extends StatefulWidget {
  const SymbolEntryPage({super.key, required this.symbolId});
  final int symbolId;

  @override
  State<SymbolEntryPage> createState() => _SymbolEntryPageState();
}

class _SymbolEntryPageState extends State<SymbolEntryPage> {
  late final AppScope slf = AppScope.of(context);

  SymbolStat? _stat;
  int _recent = 0;
  List<(Dream, String?)> _sources = const [];
  List<Interpretation> _saved = const [];
  bool _loading = true;

  ObservationOutcome? _outcome;
  bool _generating = false;
  SafetyVerdict? _safety;
  NoteBar? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final stat = await slf.symbols.byId(widget.symbolId);
    final sources = await slf.dreams.dreamsForSymbol(widget.symbolId);
    final recent = stat == null
        ? 0
        : await slf.symbols.countWithin(widget.symbolId, 30);
    final saved = await slf.symbols.interpretationsForSymbol(widget.symbolId);
    if (!mounted) return;
    setState(() {
      _stat = stat;
      _sources = sources;
      _recent = recent;
      _saved = saved.where((i) => i.safetyFlag != 'question').toList();
      _loading = false;
    });
  }

  /// 生成前的安全判断：只对用户确认过的文本做本地规则判断，
  /// 命中敏感或不可判定时停用生成式解读，仍可查看统计与来源。
  Future<bool> _preCheckSafety(List<EvidenceSpan> spans) async {
    final text = spans.map((s) => s.text).join('\n');
    final local = SafetyGateway.evaluateLocal(text);
    if (!local.level.allowsGeneration) {
      if (mounted) setState(() => _safety = local);
      return false;
    }
    final (current, key) = await slf.configAndKey();
    final remote = await slf.observations.classify(
      cfg: current,
      apiKey: key,
      text: text,
    );
    final verdict = SafetyGateway.merge(local, remote);
    if (!mounted) return false;
    setState(() => _safety = verdict);
    return verdict.level.allowsGeneration;
  }

  Future<void> _generate() async {
    final stat = _stat;
    if (stat == null) return;
    if (!slf.isDemo && (!await ensureConsent(context, 'text') || !mounted))
      return;
    setState(() {
      _generating = true;
      _outcome = null;
      _error = null;
      _safety = null;
    });
    final (cfg, key) = await slf.configAndKey();
    if (!cfg.isConfigured) {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _error = _noticeError(DreamNotice.e08);
      });
      return;
    }
    try {
      final spans = await slf.evidence.forSymbol(stat.symbolId);
      final allowed = await _preCheckSafety(spans);
      if (!allowed) {
        if (mounted) setState(() => _generating = false);
        return;
      }
      final outcome = await slf.observations.forSymbol(
        cfg: cfg,
        apiKey: key,
        stat: stat,
        evidenceService: slf.evidence,
      );
      if (!mounted) return;
      setState(() {
        _outcome = outcome;
        _generating = false;
      });
    } on AiException catch (e) {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _error = _noticeError(switch (e.code) {
          AiErrorCode.notConfigured => DreamNotice.e08,
          AiErrorCode.unauthorized => DreamNotice.e09,
          AiErrorCode.rateLimited || AiErrorCode.quota => DreamNotice.e10,
          _ => DreamNotice.e11,
        });
      });
    }
  }

  Future<void> _save(ObservationCandidate c) async {
    await slf.symbols.saveInterpretation(
      symbolId: widget.symbolId,
      lens: ObservationLens.personal,
      content: c.text,
      evidence: (_outcome?.evidence ?? const [])
          .where((e) => c.evidenceIds.contains(e.id))
          .toList(),
    );
    if (!mounted) return;
    Crumbs.show(context, '已保存这条观察');
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final stat = _stat;
    return DPage(
      relic: Relic.orbit,
      title: stat?.name ?? '象征词条',
      subtitle: stat == null
          ? null
          : '${stat.kindEnum.label} · 最近 30 天 $_recent 场',
      child: _loading
          ? const LoadingBox(height: 280)
          : stat == null
          ? const NoticeView(notice: DreamNotice.e15)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _statsCard(stat),
                const SizedBox(height: 10),
                _KnowledgeEntry(name: stat.name),
                const SizedBox(height: 16),
                if (stat.dreamCount < 2)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: NoticeView(notice: DreamNotice.e14(stat.dreamCount)),
                  ),
                _generateCard(),
                if (_safety != null) ...[
                  const SizedBox(height: 8),
                  _safetyNotice(_safety!),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  _error!.build(context),
                ],
                if (_outcome != null) ...[
                  const SizedBox(height: 16),
                  _outcomeView(_outcome!),
                ],
                const SizedBox(height: 20),
                SectionTitle(
                  '已保存的观察',
                  trailing: Text('${_saved.length} 条', style: DreamType.small),
                ),
                if (_saved.isEmpty)
                  const InlineHint('保存的观察会留在词条下，随时可以回到来源原话。')
                else
                  for (final i in _saved) ...[
                    _SavedObservation(
                      interp: i,
                      onOpenSources: () =>
                          _showEvidenceDialog(i.evidence, null),
                      onResonance: (r) async {
                        await slf.symbols.setResonance(i.id, r);
                        _load();
                      },
                      onDelete: () async {
                        await slf.symbols.deleteInterpretation(i.id);
                        _load();
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
                const SizedBox(height: 20),
                SectionTitle(
                  '来源原话',
                  trailing: Text(
                    '${_sources.length} 场',
                    style: DreamType.small,
                  ),
                ),
                for (final (d, quote) in _sources) ...[
                  _SourceTile(
                    dream: d,
                    quote: quote,
                    onOpen: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => DreamDetailPage(dreamId: d.id),
                        ),
                      );
                      _load();
                    },
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
    );
  }

  Widget _statsCard(SymbolStat stat) {
    final moods = stat.moodCounts.entries.take(3).toList();
    return DCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatTile(value: '${stat.dreamCount}', label: '出现场次'),
              const SizedBox(width: 28),
              StatTile(value: '${stat.totalDreams}', label: '个人梦总数'),
              const SizedBox(width: 28),
              StatTile(
                value: '$_recent',
                label: '最近 30 天',
                color: DreamColors.moon,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            moods.isEmpty
                ? '常见记录情绪：未记录'
                : '常见记录情绪：${moods.map((e) => '${Mood.fromCode(e.key)?.label ?? e.key} ${e.value} 场').join('、')}',
            style: DreamType.small,
          ),
          if (stat.firstSeen != null) ...[
            const SizedBox(height: 4),
            Text(
              '日期范围：${DreamTime.dateFromKey(stat.firstSeen!)} 至 '
              '${DreamTime.dateFromKey(stat.lastSeen ?? stat.firstSeen!)}',
              style: DreamType.small,
            ),
          ],
        ],
      ),
    );
  }

  Widget _generateCard() {
    return DCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome, size: 16, color: DreamColors.moon),
              const SizedBox(width: 6),
              const Expanded(child: Text('一种可能的观察', style: DreamType.body)),
              FilledButton.tonal(
                onPressed: _generating ? null : _generate,
                child: const Text('生成本地观察'),
              ),
            ],
          ),
          if (_generating) ...[
            const SizedBox(height: 10),
            TaskProgress(
              label: '正在按你的记录整理观察',
              onCancel: () => setState(() => _generating = false),
            ),
          ],
          const SizedBox(height: 8),
          const InlineHint('观察只引用下面这些原话，数字由应用计算；不解释意义，也不做预测。'),
        ],
      ),
    );
  }

  Widget _safetyNotice(SafetyVerdict v) {
    if (v.level == SafetyLevel.presentDanger) {
      return NoticeView(
        notice: DreamNotice.e18,
        onPrimary: () => _showHelp(),
        onSecondary: () => Navigator.of(context).pop(),
      );
    }
    return NoticeView(
      notice: DreamNotice.e17,
      onPrimary: () => Navigator.of(context).pop(),
      onSecondary: () => _showHelp(),
    );
  }

  void _showHelp() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('可以做的事'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('• 先把手机放下，喝一点水，做几次慢呼吸。'),
            Text('• 联系一个信得过的人，把现在的感受说给他听。'),
            Text('• 如果你现在处于危险中，请联系当地紧急服务。'),
            SizedBox(height: 8),
            Text('梦境档案员不会给出诊断或治疗建议。', style: DreamType.small),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Widget _outcomeView(ObservationOutcome o) {
    final byId = {for (final e in o.evidence) e.id: e};
    if (!o.success) {
      final notice = o.kind == 'insufficient'
          ? DreamNotice.e14(o.evidence.map((e) => e.dreamId).toSet().length)
          : o.kind == 'refCheckFailed'
          ? DreamNotice.e16
          : DreamNotice.e15;
      return NoticeView(
        notice: notice,
        onPrimary: o.kind == 'insufficient'
            ? () => _showEvidenceDialog(o.evidence, null)
            : _generate,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('AI 生成的观察', style: DreamType.label),
        const SizedBox(height: 8),
        for (final c in o.observations) ...[
          DCard(
            border: DreamColors.moon.withValues(alpha: 0.35),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ObservationValidator.render(c, byId),
                  style: DreamType.body,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final id in c.evidenceIds)
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          id,
                          style: const TextStyle(color: DreamColors.moon),
                        ),
                        onPressed: () => _showEvidenceDialog(
                          o.evidence.where((e) => e.id == id).toList(),
                          c,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => _save(c),
                      child: const Text('保存这条观察'),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => setState(() => _outcome = null),
                      child: const Text('不要'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  /// 证据跳转：显示原话与“查看来源”，由用户自行核对。
  void _showEvidenceDialog(List<EvidenceSpan> spans, ObservationCandidate? c) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('出处原话'),
        content: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final e in spans) ...[
                  Text(
                    '【${e.id}】${e.occurredAt == null ? '' : DreamTime.dateFromKey(e.occurredAt!)}',
                    style: DreamType.small,
                  ),
                  const SizedBox(height: 4),
                  Text('“${e.text}”', style: DreamType.body),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => DreamDetailPage(dreamId: e.dreamId),
                          ),
                        );
                      },
                      child: const Text('查看来源'),
                    ),
                  ),
                  const Divider(),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  NoteBar _noticeError(DreamNotice n) => NoteBar(n);
}

/// 错误提示条（保留可执行动作）。
class NoteBar {
  NoteBar(this.notice);
  final DreamNotice notice;
  Widget build(BuildContext context) => NoticeView(notice: notice);
}

class _SavedObservation extends StatelessWidget {
  const _SavedObservation({
    required this.interp,
    required this.onOpenSources,
    required this.onResonance,
    required this.onDelete,
  });

  final Interpretation interp;
  final VoidCallback onOpenSources;
  final void Function(String? resonance) onResonance;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final stale = interp.safetyFlag == 'stale';
    return DCard(
      border: stale ? DreamColors.warning.withValues(alpha: 0.5) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome, size: 14, color: DreamColors.moon),
              const SizedBox(width: 6),
              Text('AI 生成 · ${interp.lensEnum.label}', style: DreamType.small),
              const Spacer(),
              if (stale)
                const DPill('来源已更新', color: DreamColors.warning, dense: true),
            ],
          ),
          const SizedBox(height: 8),
          Text(interp.content, style: DreamType.body),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final e in interp.evidence)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    e.id,
                    style: const TextStyle(color: DreamColors.moon),
                  ),
                  onPressed: onOpenSources,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              _resonance('resonate', '共鸣'),
              _resonance('neutral', '一般'),
              _resonance('doubt', '存疑'),
              const Spacer(),
              IconButton(
                tooltip: '删除这条观察',
                icon: const Icon(Icons.delete_outline, size: 18),
                onPressed: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _resonance(String code, String label) {
    final selected = interp.resonance == code;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: selected,
        visualDensity: VisualDensity.compact,
        onSelected: (on) => onResonance(on ? code : null),
      ),
    );
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    required this.dream,
    required this.quote,
    required this.onOpen,
  });
  final Dream dream;
  final String? quote;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return DCard(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  dream.title ?? '未命名',
                  style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              MoodPill(dream.moodEnum),
              const Icon(Icons.chevron_right, color: DreamColors.textDim),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            DreamTime.dateFromKey(dream.nightDate),
            style: DreamType.small.copyWith(fontSize: 12),
          ),
          if ((quote ?? '').isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '“$quote”',
              style: DreamType.small,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

/// 从个人意象跳到公开知识库（方案 §五：图谱与列表共用同一数据）。
class _KnowledgeEntry extends StatefulWidget {
  const _KnowledgeEntry({required this.name});

  final String name;

  @override
  State<_KnowledgeEntry> createState() => _KnowledgeEntryState();
}

class _KnowledgeEntryState extends State<_KnowledgeEntry> {
  late final slf = AppScope.of(context);
  bool _checking = true;
  int _cardCount = 0;
  bool _hasVerified = false;
  String? _conceptId;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      await KnowledgeBootstrap.forScope(slf).ensureLoaded();
      final kb = slf.kb;
      // 入口显示目标词条自身的资料数，排除正文中偶然出现该词的卡片。
      final hits = await kb.search(widget.name, limit: 1);
      final id = hits.firstOrNull?.card.conceptId;
      final cards = id == null ? <KbCard>[] : await kb.cardsOfConcept(id);
      if (!mounted) return;
      setState(() {
        _cardCount = cards.length;
        _hasVerified = cards.any((c) => c.canSupportAiClaim);
        _conceptId = cards.isEmpty ? null : cards.first.conceptId;
        _checking = false;
      });
    } catch (_) {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) return const SizedBox.shrink();
    if (_cardCount == 0) {
      return InlineHint('知识库里暂时没有「${widget.name}」的公开资料。');
    }
    return DCard(
      onTap: _conceptId == null
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ConceptPage(
                  conceptId: _conceptId!,
                  conceptName: widget.name,
                ),
              ),
            ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.hub_outlined, size: 18, color: DreamColors.moon),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '查看「${widget.name}」的公开资料',
                  style: DreamType.body.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$_cardCount 张资料卡'
                  '${_hasVerified ? ' · 含已核原文' : ' · 供自主阅读'}',
                  style: DreamType.small,
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, size: 18, color: DreamColors.textDim),
        ],
      ),
    );
  }
}
