import '../record/draft_flow.dart' show ensureConsent;
import '../sculpture.dart';

import 'package:flutter/material.dart';

import '../../ai/errors.dart';
import '../../ai/safety.dart';
import '../../core/models.dart';
import '../../core/notices.dart';
import '../../core/theme.dart';
import '../../core/time.dart';
import '../../services/app_scope.dart';
import '../common.dart';
import '../widgets.dart';

/// S21 反问式解梦（F3.3）：AI 只提开放式问题，用户自填理解；
/// 自填内容可编辑或删除，生成内容与个人笔记分字段保存。
class ReflectionPage extends StatefulWidget {
  const ReflectionPage({super.key, required this.dreamId});
  final int dreamId;

  @override
  State<ReflectionPage> createState() => _ReflectionPageState();
}

class _ReflectionPageState extends State<ReflectionPage> {
  late final AppScope slf = AppScope.of(context);

  Dream? _dream;
  final Map<int, TextEditingController> _notes = {};
  List<Interpretation> _questions = const [];
  List<Interpretation> _notesSaved = const [];
  bool _loading = true;
  bool _asking = false;
  SafetyVerdict? _safety;
  DreamNotice? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _notes.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final d = await slf.dreams.byId(widget.dreamId);
    final all = d == null
        ? const <Interpretation>[]
        : await slf.symbols.interpretationsForDream(d.id);
    if (!mounted) return;
    setState(() {
      _dream = d;
      _questions = all.where((i) => i.safetyFlag == 'question').toList();
      _notesSaved = all
          .where(
            (i) =>
                i.lensEnum == ObservationLens.narrative &&
                i.userNote != null &&
                i.safetyFlag == 'note',
          )
          .toList();
      for (final q in _questions) {
        _notes.putIfAbsent(
          q.id,
          () => TextEditingController(text: q.userNote ?? ''),
        );
      }
      _loading = false;
    });
  }

  Future<void> _ask() async {
    final d = _dream;
    if (d == null) return;
    if (!slf.isDemo && (!await ensureConsent(context, 'text') || !mounted))
      return;
    setState(() {
      _asking = true;
      _error = null;
      _safety = null;
    });
    final local = SafetyGateway.evaluateLocal(d.text);
    if (!local.level.allowsGeneration) {
      if (!mounted) return;
      setState(() {
        _asking = false;
        _safety = local;
      });
      return;
    }
    final (cfg, key) = await slf.configAndKey();
    if (!cfg.isConfigured) {
      if (!mounted) return;
      setState(() {
        _asking = false;
        _error = DreamNotice.e08;
      });
      return;
    }
    try {
      final qs = await slf.observations.reflectionQuestions(
        cfg: cfg,
        apiKey: key,
        dream: d,
      );
      for (final q in qs) {
        await slf.symbols.saveReflectionQuestion(d.id, q);
      }
      if (!mounted) return;
      setState(() => _asking = false);
      await _load();
    } on AiException catch (e) {
      if (!mounted) return;
      setState(() {
        _asking = false;
        _error = switch (e.code) {
          AiErrorCode.notConfigured => DreamNotice.e08,
          AiErrorCode.unauthorized => DreamNotice.e09,
          AiErrorCode.rateLimited || AiErrorCode.quota => DreamNotice.e10,
          _ => DreamNotice.e11,
        };
      });
    }
  }

  Future<void> _saveNote(Interpretation q) async {
    final text = _notes[q.id]?.text.trim() ?? '';
    await slf.symbols.setUserNote(q.id, text.isEmpty ? null : text);
    if (text.isEmpty) {
      await slf.symbols.deleteInterpretation(q.id);
    } else {
      await slf.db.run(
        "UPDATE interpretations SET safety_flag = 'note' WHERE id = ?",
        [q.id],
      );
    }
    if (!mounted) return;
    Crumbs.show(context, text.isEmpty ? '已删除这条理解' : '已保存我的理解');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return DPage(
      relic: Relic.orbit,
      title: '反问式解梦',
      subtitle: '问题只是起点，答案由你写',
      child: _loading
          ? const LoadingBox(height: 280)
          : _dream == null
          ? const NoticeView(notice: DreamNotice.e16)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const InlineHint('AI 只提出开放问题，不给出解释或预测。你可以跳过任何一条。'),
                const SizedBox(height: 12),
                if (_safety != null)
                  NoticeView(
                    notice: _safety!.level == SafetyLevel.presentDanger
                        ? DreamNotice.e18
                        : DreamNotice.e17,
                    onPrimary: () => Navigator.of(context).pop(),
                  )
                else
                  FilledButton.icon(
                    onPressed: _asking ? null : _ask,
                    icon: const Icon(Icons.help_outline, size: 18),
                    label: const Text('请给我两个问题'),
                  ),
                if (_asking) ...[
                  const SizedBox(height: 10),
                  TaskProgress(
                    label: '正在根据这场梦提问',
                    onCancel: () => setState(() => _asking = false),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  NoticeView(notice: _error!),
                ],
                const SizedBox(height: 16),
                if (_questions.isEmpty && _notesSaved.isEmpty)
                  const InlineHint('还没有问题。可以先生成，也可以直接写下你自己的理解。')
                else ...[
                  for (final q in _questions) ...[
                    DCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.help_outline,
                                size: 16,
                                color: DreamColors.moon,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  q.content,
                                  style: DreamType.body.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _notes.putIfAbsent(
                              q.id,
                              () =>
                                  TextEditingController(text: q.userNote ?? ''),
                            ),
                            minLines: 2,
                            maxLines: 5,
                            decoration: const InputDecoration(
                              hintText: '我的理解（存在本机，只有你能看到）',
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              TextButton(
                                onPressed: () => _saveNote(q),
                                child: const Text('保存'),
                              ),
                              const Spacer(),
                              TextButton(
                                onPressed: () async {
                                  await slf.symbols.deleteInterpretation(q.id);
                                  await _load();
                                },
                                style: TextButton.styleFrom(
                                  foregroundColor: DreamColors.textDim,
                                ),
                                child: const Text('跳过这个问题'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  for (final n in _notesSaved) ...[
                    DCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(n.content, style: DreamType.small),
                          const SizedBox(height: 6),
                          Text(n.userNote ?? '', style: DreamType.dreamBody),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Text(
                                '${n.createdAt.isEmpty ? '' : _fmt(n.createdAt)} · 我的理解',
                                style: DreamType.small.copyWith(fontSize: 12),
                              ),
                              const Spacer(),
                              IconButton(
                                tooltip: '删除',
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                ),
                                onPressed: () async {
                                  await slf.symbols.deleteInterpretation(n.id);
                                  await _load();
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ],
            ),
    );
  }

  static String _fmt(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    return '${d.month}月${d.day}日 ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}

/// 供详情页调用：保留 Dream 类型引用，避免未使用导入告警时被误删。
typedef ReflectionDream = Dream;

/// 本地日期工具复用（夜间日期显示）。
String reflectionDateLabel(Dream d) => DreamTime.dateFromKey(d.nightDate);
