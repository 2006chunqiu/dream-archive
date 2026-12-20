import '../record/draft_flow.dart' show ensureConsent;
import '../sculpture.dart';

import 'dart:convert';

import 'package:flutter/material.dart';

import '../../ai/client.dart';
import '../../ai/errors.dart';
import '../../ai/prompts.dart';
import '../../ai/safety.dart';
import '../../core/models.dart';
import '../../core/notices.dart';
import '../../core/theme.dart';
import '../../core/time.dart';
import '../../services/app_scope.dart';
import '../common.dart';
import '../library/dream_detail.dart';
import '../widgets.dart';
import 'share_confirm.dart';

enum PickMode { continueDream, card }

/// 创作入口：选择一场梦（S24/S26 的第一步）。
class PickDreamPage extends StatefulWidget {
  const PickDreamPage({super.key, required this.mode});
  final PickMode mode;

  @override
  State<PickDreamPage> createState() => _PickDreamPageState();
}

class _PickDreamPageState extends State<PickDreamPage> {
  late final AppScope slf = AppScope.of(context);
  List<Dream> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await slf.dreams.list(includeSample: slf.state.sampleMode);
    if (!mounted) return;
    setState(() {
      _items = all.where((d) => d.status == DreamStatus.ready).toList();
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isCard = widget.mode == PickMode.card;
    return DPage(
      relic: Relic.prism,
      title: isCard ? '选择一场梦做卡片' : '选择一场梦续写',
      subtitle: isCard ? '卡片会先做本地脱敏，再交给你确认' : '原梦只读，三种走向各自保存',
      child: _loading
          ? const LoadingBox(height: 240)
          : _items.isEmpty
          ? NoticeView(
              notice: DreamNotice.e26,
              onPrimary: () => goToTab(context, 1),
            )
          : Column(
              children: [
                for (final d in _items) ...[
                  DCard(
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => isCard
                              ? CardComposePage(dreamId: d.id)
                              : ContinuationStartPage(dreamId: d.id),
                        ),
                      );
                      _load();
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                d.title ?? '未命名',
                                style: DreamType.body.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            MoodPill(d.moodEnum, intensity: d.moodIntensity),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          d.text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: DreamType.small,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          DreamTime.dateFromKey(d.nightDate),
                          style: DreamType.small.copyWith(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
    );
  }
}

/// S24 梦境续写：生成三种走向，选一保存，永久标记来源。
class ContinuationStartPage extends StatefulWidget {
  const ContinuationStartPage({super.key, required this.dreamId});
  final int dreamId;

  @override
  State<ContinuationStartPage> createState() => _ContinuationStartPageState();
}

class _Branch {
  _Branch(this.title, this.text);
  final String title;
  final String text;
}

class _ContinuationStartPageState extends State<ContinuationStartPage> {
  late final AppScope slf = AppScope.of(context);
  Dream? _dream;
  List<_Branch> _branches = const [];
  int? _selected;
  final _edit = TextEditingController();
  bool _loading = true;
  bool _generating = false;
  bool _saving = false;
  SafetyVerdict? _safety;
  DreamNotice? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _edit.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final d = await slf.dreams.byId(widget.dreamId);
    if (!mounted) return;
    setState(() {
      _dream = d;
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
      _branches = const [];
      _selected = null;
    });
    final local = SafetyGateway.evaluateLocal(d.text);
    if (!local.level.allowsGeneration) {
      setState(() {
        _generating = false;
        _safety = local;
      });
      return;
    }
    final (ServiceConfig cfg, String? key) = await slf.configAndKey();
    if (!cfg.isConfigured) {
      setState(() {
        _generating = false;
        _error = DreamNotice.e08;
      });
      return;
    }
    try {
      final raw = await slf.client.chat(
        cfg: cfg,
        apiKey: key,
        system: Prompts.continuationSystem,
        feature: 'continuation',
        user: '原文：\n${d.text}',
        temperature: 0.9,
      );
      final json = extractJsonObject(raw);
      final list = (json?['branches'] as List?) ?? const [];
      final branches = <_Branch>[];
      for (final item in list) {
        if (item is! Map<String, dynamic>) continue;
        final text = (item['text'] ?? '').toString().trim();
        if (text.isEmpty) continue;
        final title = (item['title'] ?? '').toString().trim();
        branches.add(
          _Branch(title.isEmpty ? '走向 ${branches.length + 1}' : title, text),
        );
        if (branches.length == 3) break;
      }
      if (branches.length < 3) {
        throw AiException(AiErrorCode.invalidSchema);
      }
      if (!mounted) return;
      setState(() {
        _branches = branches;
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

  Future<void> _save() async {
    final d = _dream;
    final idx = _selected;
    if (d == null || idx == null) return;
    final text = _edit.text.trim().isEmpty
        ? _branches[idx].text
        : _edit.text.trim();
    setState(() => _saving = true);
    final id = await slf.misc.insertCreation(
      type: CreationType.continuation,
      dreamId: d.id,
      content: text,
      isAiGenerated: true,
      params: {
        'title': _branches[idx].title,
        'source_dream': d.id,
        'source_revision': d.revision,
        'branch_index': idx,
        'prompt': 'P-CONTINUE-1',
      },
    );
    final created = await slf.misc.creation(id);
    if (!mounted) return;
    setState(() => _saving = false);
    if (created == null) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => ContinuationView(creation: created)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _dream;
    return Scaffold(
      appBar: StudioBar(
        Relic.prism,
        title: const Text('梦境续写', style: DreamType.pageTitle),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: (_selected == null || _saving) ? null : _save,
            child: Text(_saving ? '保存中…' : '保存这个走向为 AI 生成'),
          ),
        ),
      ),
      body: _loading
          ? const LoadingBox(height: 280)
          : d == null
          ? const Padding(
              padding: EdgeInsets.all(16),
              child: NoticeView(notice: DreamNotice.e16),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                DCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text('原梦（只读）', style: DreamType.label),
                          const Spacer(),
                          DPill(
                            '修订 ${d.revision}',
                            color: DreamColors.textDim,
                            dense: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        d.text,
                        maxLines: 6,
                        overflow: TextOverflow.ellipsis,
                        style: DreamType.dreamBody.copyWith(fontSize: 15),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (_safety != null)
                  NoticeView(
                    notice: _safety!.level == SafetyLevel.presentDanger
                        ? DreamNotice.e18
                        : DreamNotice.e17,
                    onPrimary: () => Navigator.of(context).pop(),
                  )
                else ...[
                  Row(
                    children: [
                      Expanded(child: Text('三种走向', style: DreamType.section)),
                      FilledButton.tonal(
                        onPressed: _generating ? null : _generate,
                        child: Text(_branches.isEmpty ? '生成三走向' : '重新生成'),
                      ),
                    ],
                  ),
                  if (_generating) ...[
                    const SizedBox(height: 10),
                    TaskProgress(
                      label: '正在写三种走向',
                      onCancel: () => setState(() => _generating = false),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    NoticeView(notice: _error!, onPrimary: _generate),
                  ],
                  const SizedBox(height: 12),
                  for (var i = 0; i < _branches.length; i++) ...[
                    DCard(
                      onTap: () => setState(() {
                        _selected = i;
                        _edit.text = _branches[i].text;
                      }),
                      border: _selected == i ? DreamColors.dream : null,
                      color: _selected == i
                          ? DreamColors.dream.withValues(alpha: 0.12)
                          : DreamColors.card,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                _selected == i
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_unchecked,
                                size: 18,
                                color: _selected == i
                                    ? DreamColors.dream
                                    : DreamColors.textDim,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _branches[i].title,
                                  style: DreamType.body.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _branches[i].text,
                            style: DreamType.dreamBody.copyWith(fontSize: 15),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (_selected != null) ...[
                    const SizedBox(height: 8),
                    const Text('选定后可以改写：', style: DreamType.label),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _edit,
                      minLines: 4,
                      maxLines: 10,
                      style: DreamType.dreamBody,
                    ),
                  ],
                ],
              ],
            ),
    );
  }
}

/// 续写作品查看：只读，永久标记“AI 生成”与来源。
class ContinuationView extends StatefulWidget {
  const ContinuationView({super.key, required this.creation});
  final Creation creation;

  @override
  State<ContinuationView> createState() => _ContinuationViewState();
}

class _ContinuationViewState extends State<ContinuationView> {
  late final AppScope slf = AppScope.of(context);

  @override
  Widget build(BuildContext context) {
    final c = widget.creation;
    return DPage(
      relic: Relic.prism,
      title: c.title ?? '续写',
      subtitle: '续写与原梦分别保存',
      actions: [
        IconButton(
          tooltip: '删除',
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            final ok = await confirmDialog(
              context,
              title: '删除这个续写？',
              body: '只删除续写本身，原梦不受影响。',
              confirmLabel: '删除',
              danger: true,
            );
            if (!ok || !mounted) return;
            await slf.misc.deleteCreation(c.id);
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const DPill(
                'AI 生成',
                color: DreamColors.moon,
                icon: Icons.auto_awesome,
              ),
              const SizedBox(width: 8),
              if (c.dreamId != null)
                ActionChip(
                  label: Text('源梦 #${c.dreamId}'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DreamDetailPage(dreamId: c.dreamId!),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          DCard(
            child: SelectableText(
              c.contentText,
              style: DreamType.dreamBody.copyWith(
                fontFamily: DreamType.serifFamily,
                fontFamilyFallback: DreamType.serifFallback,
              ),
            ),
          ),
          const SizedBox(height: 12),
          InlineHint('已保存于 ${_fmt(c.createdAt)}；续写、解读与原梦分别保存。'),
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

/// S26 卡片编辑：文案、排版（本地模板）。配图不启用（E19 文案）。
class CardComposePage extends StatefulWidget {
  const CardComposePage({super.key, required this.dreamId});
  final int dreamId;

  @override
  State<CardComposePage> createState() => _CardComposePageState();
}

class _CardComposePageState extends State<CardComposePage> {
  late final AppScope slf = AppScope.of(context);
  final _title = TextEditingController();
  final _body = TextEditingController();
  Dream? _dream;
  int _template = 0;
  bool _loading = true;
  bool _saving = false;

  static const _templates = ['米色纸笺', '杏子日落', '青叶晨雾'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final d = await slf.dreams.byId(widget.dreamId);
    if (!mounted) return;
    setState(() {
      _dream = d;
      _title.text = d?.title ?? '一场梦';
      final text = d?.text ?? '';
      _body.text = text.length <= 90 ? text : '${text.substring(0, 90)}…';
      _loading = false;
    });
  }

  Future<void> _toConfirm() async {
    final d = _dream;
    if (d == null) return;
    if (_body.text.trim().isEmpty) return;
    setState(() => _saving = true);
    final id = await slf.misc.insertCreation(
      type: CreationType.card,
      dreamId: d.id,
      content: _body.text.trim(),
      params: {
        'title': _title.text.trim(),
        'template': _template,
        'source_dream': d.id,
        'source_revision': d.revision,
      },
    );
    final created = await slf.misc.creation(id);
    if (!mounted) return;
    setState(() => _saving = false);
    if (created == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => CardPreviewPage(creation: created)),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: StudioBar(
        Relic.prism,
        title: const Text('梦境卡片', style: DreamType.pageTitle),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: (_loading || _saving) ? null : _toConfirm,
            child: const Text('预览梦境卡片'),
          ),
        ),
      ),
      body: _loading
          ? const LoadingBox(height: 280)
          : _dream == null
          ? const Padding(
              padding: EdgeInsets.all(16),
              child: NoticeView(notice: DreamNotice.e16),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                const Text('标题', style: DreamType.label),
                const SizedBox(height: 6),
                TextField(controller: _title, maxLength: 16),
                const Text('短文', style: DreamType.label),
                const SizedBox(height: 6),
                TextField(
                  controller: _body,
                  minLines: 4,
                  maxLines: 8,
                  style: DreamType.dreamBody,
                ),
                const SizedBox(height: 8),
                Text('排版：${_templates[_template]}', style: DreamType.label),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (var i = 0; i < _templates.length; i++)
                      ChoiceChip(
                        label: Text(_templates[i]),
                        selected: _template == i,
                        onSelected: (on) {
                          if (on) setState(() => _template = i);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                if (!slf.isDemo)
                  const NoticeView(notice: DreamNotice.e19, compact: true),
                const SizedBox(height: 8),
                const InlineHint('使用本地排版与内置图案。卡片预览后还可核对脱敏结果。'),
              ],
            ),
    );
  }
}

/// S26 卡片预览：本地渲染（渐变 + 衬线字 + 内置纹样），可继续确认分享。
class CardPreviewPage extends StatefulWidget {
  const CardPreviewPage({super.key, required this.creation});
  final Creation creation;

  @override
  State<CardPreviewPage> createState() => _CardPreviewPageState();
}

class _CardPreviewPageState extends State<CardPreviewPage> {
  late final AppScope slf = AppScope.of(context);

  @override
  Widget build(BuildContext context) {
    final c = widget.creation;
    final template = _templateOf(c);
    return Scaffold(
      appBar: StudioBar(
        Relic.prism,
        title: const Text('卡片预览', style: DreamType.pageTitle),
        actions: [
          IconButton(
            tooltip: '删除',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await confirmDialog(
                context,
                title: '删除这张卡片？',
                body: '只删除卡片本身，原梦不受影响。',
                confirmLabel: '删除',
                danger: true,
              );
              if (!ok || !mounted) return;
              await slf.misc.deleteCreation(c.id);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          DreamCardFace(
            title: c.title ?? '一场梦',
            body: c.contentText,
            template: template,
          ),
          const SizedBox(height: 16),
          const InlineHint('预览基于最终文案快照；进入下一步会先在本地替换已知姓名与地点。'),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ShareConfirmPage(creation: c),
                ),
              );
            },
            icon: const Icon(Icons.privacy_tip_outlined, size: 18),
            label: const Text('确认分享这张卡片'),
          ),
        ),
      ),
    );
  }

  static int _templateOf(Creation c) {
    try {
      final j = jsonDecode(c.paramsJson ?? '{}') as Map<String, dynamic>;
      return (j['template'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }
}

/// 本地卡片排版：渐变底 + 内置抽象纹样 + 衬线梦正文。
class DreamCardFace extends StatelessWidget {
  const DreamCardFace({
    super.key,
    required this.title,
    required this.body,
    this.template = 0,
  });

  final String title;
  final String body;
  final int template;

  @override
  Widget build(BuildContext context) {
    final palette = switch (template % 3) {
      1 => const [Color(0xFFFFE6CA), Color(0xFFFFF7EE)],
      2 => const [Color(0xFFDFEDDC), Color(0xFFF9F8E5)],
      _ => const [Color(0xFFFCF6EC), Color(0xFFF0E7D0)],
    };
    return AspectRatio(
      aspectRatio: 3 / 4,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DreamSpace.cardRadius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: palette,
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _CardPatternPainter(color: DreamColors.moon),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '· 梦境档案员 ·',
                    style: DreamType.small.copyWith(
                      letterSpacing: 2,
                      color: DreamColors.textDim,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    title,
                    style: DreamType.section.copyWith(
                      fontSize: 20,
                      color: DreamColors.text,
                      fontFamily: DreamType.serifFamily,
                      fontFamilyFallback: DreamType.serifFallback,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Text(
                        body,
                        style: DreamType.dreamBody.copyWith(
                          color: DreamColors.text,
                          fontFamily: DreamType.serifFamily,
                          fontFamilyFallback: DreamType.serifFallback,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '本地排版 · 由你确认后才会分享',
                    style: DreamType.small.copyWith(
                      fontSize: 11,
                      color: DreamColors.textDim,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 内置抽象纹样（无外部资源，离线可用）。
class _CardPatternPainter extends CustomPainter {
  _CardPatternPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color.withValues(alpha: 0.18);
    final center = Offset(size.width * 0.82, size.height * 0.18);
    for (var i = 1; i <= 6; i++) {
      canvas.drawCircle(center, i * size.width * 0.09, paint);
    }
    final moon = Paint()..color = color.withValues(alpha: 0.28);
    canvas.drawCircle(center, size.width * 0.07, moon);
    final wave = Path()..moveTo(0, size.height * 0.86);
    for (var x = 0.0; x <= size.width; x += size.width / 24) {
      final y = size.height * 0.86 + (x / size.width) * -8;
      wave.lineTo(x, y);
    }
    canvas.drawPath(wave, paint..color = color.withValues(alpha: 0.22));
  }

  @override
  bool shouldRepaint(covariant _CardPatternPainter oldDelegate) =>
      oldDelegate.color != color;
}
