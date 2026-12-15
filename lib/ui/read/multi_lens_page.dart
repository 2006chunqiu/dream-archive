import '../record/draft_flow.dart' show ensureConsent;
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
import '../common.dart';
import '../widgets.dart';

/// S20 多视角观察：叙事情绪、个人意象、白天残留三种角度，各自受证据约束（F3.2）。
class MultiLensPage extends StatefulWidget {
  const MultiLensPage({super.key, required this.dreamId});
  final int dreamId;

  @override
  State<MultiLensPage> createState() => _MultiLensPageState();
}

class _MultiLensPageState extends State<MultiLensPage> {
  late final AppScope slf = AppScope.of(context);

  Dream? _dream;
  ObservationLens _lens = ObservationLens.narrative;
  List<EvidenceSpan> _evidence = const [];
  ObservationOutcome? _outcome;
  final Map<ObservationLens, ObservationOutcome> _byLens = {};
  List<Interpretation> _saved = const [];
  bool _loading = true;
  bool _generating = false;
  SafetyVerdict? _safety;
  DreamNotice? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await slf.dreams.byId(widget.dreamId);
    final evidence = d == null
        ? const <EvidenceSpan>[]
        : await slf.evidence.forDream(d.id);
    final saved = d == null
        ? const <Interpretation>[]
        : await slf.symbols.interpretationsForDream(d.id);
    if (!mounted) return;
    setState(() {
      _dream = d;
      _evidence = evidence;
      _saved = saved
          .where(
            (i) => i.lensEnum != ObservationLens.personal || i.symbolId == null,
          )
          .toList();
      _outcome = _byLens[_lens];
      _loading = false;
    });
  }

  Future<void> _generate() async {
    final d = _dream;
    if (d == null) return;
    if (!slf.isDemo && (!await ensureConsent(context, 'text') || !mounted))
      return;
    setState(() {
      _generating = true;
      _error = null;
      _safety = null;
    });
    // 安全判断：先本地规则，再可选云部分类；不允许生成时停用入口。
    final local = SafetyGateway.evaluateLocal(d.text);
    final (cfg, key) = await slf.configAndKey();
    SafetyVerdict verdict = local;
    if (local.level == SafetyLevel.ok && cfg.isConfigured) {
      final remote = await slf.observations.classify(
        cfg: cfg,
        apiKey: key,
        text: d.text,
      );
      verdict = SafetyGateway.merge(local, remote);
    }
    if (!verdict.level.allowsGeneration) {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _safety = verdict;
      });
      return;
    }
    if (!cfg.isConfigured) {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _error = DreamNotice.e08;
      });
      return;
    }
    try {
      final outcome = await slf.observations.forDream(
        cfg: cfg,
        apiKey: key,
        dream: d,
        lens: _lens,
        evidenceService: slf.evidence,
      );
      if (!mounted) return;
      setState(() {
        _byLens[_lens] = outcome;
        _outcome = outcome;
        _generating = false;
      });
    } on AiException catch (e) {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _error = switch (e.code) {
          AiErrorCode.notConfigured => DreamNotice.e08,
          AiErrorCode.unauthorized => DreamNotice.e09,
          AiErrorCode.rateLimited || AiErrorCode.quota => DreamNotice.e10,
          _ => DreamNotice.e11,
        };
      });
    }
  }

  Future<void> _save(ObservationCandidate c) async {
    await slf.symbols.saveInterpretation(
      dreamId: widget.dreamId,
      lens: _lens,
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
    final d = _dream;
    return DPage(
      relic: Relic.orbit,
      title: '多视角观察',
      subtitle: d?.title ?? '只看这一场梦',
      child: _loading
          ? const LoadingBox(height: 280)
          : d == null
          ? const NoticeView(notice: DreamNotice.e16)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final l in ObservationLens.values)
                      ChoiceChip(
                        label: Text(l.label),
                        selected: _lens == l,
                        onSelected: (on) {
                          if (!on) return;
                          setState(() {
                            _lens = l;
                            _outcome = _byLens[l];
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                InlineHint(_lensHint(_lens)),
                const SizedBox(height: 16),
                if (_safety != null)
                  NoticeView(
                    notice: _safety!.level == SafetyLevel.presentDanger
                        ? DreamNotice.e18
                        : DreamNotice.e17,
                    onPrimary: () => Navigator.of(context).pop(),
                  )
                else ...[
                  FilledButton.icon(
                    onPressed: _generating ? null : _generate,
                    icon: const Icon(Icons.auto_awesome, size: 18),
                    label: const Text('生成这一视角的观察'),
                  ),
                  if (_generating) ...[
                    const SizedBox(height: 10),
                    TaskProgress(
                      label: '正在按证据整理',
                      onCancel: () => setState(() => _generating = false),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    NoticeView(notice: _error!),
                  ],
                  if (_outcome != null) ...[
                    const SizedBox(height: 16),
                    _outcomeBlock(_outcome!),
                  ],
                ],
                const SizedBox(height: 20),
                SectionTitle(
                  '可引用的原话',
                  trailing: Text(
                    '${_evidence.length} 条',
                    style: DreamType.small,
                  ),
                ),
                for (final e in _evidence) ...[
                  DCard(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DPill(e.id, color: DreamColors.moon, dense: true),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('“${e.text}”', style: DreamType.body),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (_saved.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const SectionTitle('这场梦已保存的观察'),
                  for (final i in _saved)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: DCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                DPill(
                                  i.lensEnum.label,
                                  color: DreamColors.textDim,
                                  dense: true,
                                ),
                                const Spacer(),
                                if (i.safetyFlag == 'stale')
                                  const DPill(
                                    '来源已更新',
                                    color: DreamColors.warning,
                                    dense: true,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(i.content, style: DreamType.body),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                for (final e in i.evidence)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: DPill(
                                      e.id,
                                      color: DreamColors.moon,
                                      dense: true,
                                    ),
                                  ),
                                const Spacer(),
                                IconButton(
                                  tooltip: '删除',
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 18,
                                  ),
                                  onPressed: () async {
                                    await slf.symbols.deleteInterpretation(
                                      i.id,
                                    );
                                    _load();
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
    );
  }

  Widget _outcomeBlock(ObservationOutcome o) {
    if (!o.success) {
      return NoticeView(
        notice: o.kind == 'insufficient' ? DreamNotice.e15 : DreamNotice.e16,
        onPrimary: _generate,
      );
    }
    final byId = {for (final e in o.evidence) e.id: e};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
                const SizedBox(height: 8),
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
                        onPressed: () {
                          final e = byId[id];
                          if (e == null) return;
                          showDialog<void>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text('出处 ${e.id}'),
                              content: Text(
                                '“${e.text}”\n\n'
                                '${e.occurredAt == null ? '' : DreamTime.dateFromKey(e.occurredAt!)}'
                                ' · 修订 ${e.revision}',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: const Text('关闭'),
                                ),
                              ],
                            ),
                          );
                        },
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

  static String _lensHint(ObservationLens l) => switch (l) {
    ObservationLens.narrative => '叙事情绪：看这套叙述里情绪怎样变化，只引用这一场梦的原话。',
    ObservationLens.personal => '个人意象：看哪些意象在梦里反复出现，不做跨梦结论。',
    ObservationLens.residue => '白天残留：结合睡前打点与原文，看白天留下什么。',
  };
}
