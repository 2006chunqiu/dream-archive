import 'dart:async';

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/notices.dart';
import '../core/theme.dart';

/// 卡片（圆角 16dp，抬升表面可点击）
class DCard extends StatelessWidget {
  const DCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
    this.border,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding, child: child);
    return Material(
      color: color ?? DreamColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DreamSpace.cardRadius),
        side: BorderSide(color: border ?? DreamColors.hairline),
      ),
      child: onTap == null
          ? content
          : InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(DreamSpace.cardRadius),
              splashColor: DreamColors.dream.withValues(alpha: 0.08),
              highlightColor: DreamColors.dream.withValues(alpha: 0.05),
              child: content,
            ),
    );
  }
}

/// 分区标题（18sp）
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Row(
        children: [
          Expanded(child: Text(text, style: DreamType.section)),
          ?trailing,
        ],
      ),
    );
  }
}

/// 小标签（辅助文字 13sp，圆角）
class DPill extends StatelessWidget {
  const DPill(
    this.label, {
    super.key,
    this.color = DreamColors.textDim,
    this.background,
    this.icon,
    this.dense = false,
  });

  final String label;
  final Color color;
  final Color? background;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 8 : 10,
        vertical: dense ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: background ?? color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: dense ? 12 : 13,
              height: 1.3,
              color: color,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// 情绪标签（受控枚举中文名）
class MoodPill extends StatelessWidget {
  const MoodPill(this.mood, {super.key, this.intensity});
  final Mood? mood;
  final int? intensity;

  @override
  Widget build(BuildContext context) {
    if (mood == null) return const SizedBox.shrink();
    final color = _moodColor(mood!);
    final label = intensity == null
        ? mood!.label
        : '${mood!.label} ${'·' * intensity!}';
    return DPill(label, color: color);
  }

  static Color _moodColor(Mood m) => switch (m) {
    Mood.calm => DreamColors.moon,
    Mood.joy || Mood.wonder => DreamColors.success,
    Mood.longing || Mood.confused => const Color(0xFF675239),
    Mood.sad || Mood.fear => DreamColors.error,
    Mood.angry => const Color(0xFFAC3C28),
    Mood.tense => DreamColors.warning,
  };
}

/// 状态标签：同时用图标和文案表达（视觉规范）
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key, this.reason});
  final DreamStatus status;
  final String? reason;

  @override
  Widget build(BuildContext context) {
    final (color, icon, label) = switch (status) {
      DreamStatus.recording => (
        DreamColors.error,
        Icons.fiber_manual_record,
        '录音中',
      ),
      DreamStatus.localDraft => (
        DreamColors.textDim,
        Icons.save_outlined,
        '本地草稿',
      ),
      DreamStatus.pendingAsr => (DreamColors.warning, Icons.graphic_eq, '等待转写'),
      DreamStatus.pendingAi => (
        DreamColors.warning,
        Icons.auto_awesome_outlined,
        '等待整理',
      ),
      DreamStatus.review => (DreamColors.dream, Icons.task_alt, '待确认'),
      DreamStatus.ready => (
        DreamColors.success,
        Icons.check_circle_outline,
        '已入库',
      ),
    };
    return DPill(
      reason == null ? label : '$label · $reason',
      color: color,
      icon: icon,
    );
  }
}

/// 空状态／错误提示（附录 A）
/// 保留一个明确入口；同时暴露 Semantics 供读屏识别。
class NoticeView extends StatelessWidget {
  const NoticeView({
    super.key,
    required this.notice,
    this.onPrimary,
    this.onSecondary,
    this.compact = false,
  });

  final DreamNotice notice;
  final VoidCallback? onPrimary;
  final VoidCallback? onSecondary;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (notice.tone) {
      NoticeTone.info => (DreamColors.moon, Icons.info_outline),
      NoticeTone.warning => (DreamColors.warning, Icons.error_outline),
      NoticeTone.error => (DreamColors.error, Icons.error_outline),
      NoticeTone.danger => (
        DreamColors.error,
        Icons.health_and_safety_outlined,
      ),
      NoticeTone.success => (DreamColors.success, Icons.check_circle_outline),
    };
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 20, semanticLabel: notice.title),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    notice.title,
                    style: DreamType.body.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.5,
                    ),
                  ),
                  if (notice.body.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(notice.body, style: DreamType.small),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (onPrimary != null || onSecondary != null) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onPrimary != null && notice.primaryAction != null)
                FilledButton.tonal(
                  onPressed: onPrimary,
                  child: Text(notice.primaryAction!),
                ),
              if (onSecondary != null && notice.secondaryAction != null)
                OutlinedButton(
                  onPressed: onSecondary,
                  child: Text(notice.secondaryAction!),
                ),
            ],
          ),
        ],
      ],
    );
    return Semantics(
      container: true,
      liveRegion: true,
      label: '${notice.code} ${notice.title} ${notice.body}',
      child: compact
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: body,
            )
          : DCard(
              color: color.withValues(alpha: 0.07),
              border: color.withValues(alpha: 0.35),
              child: body,
            ),
    );
  }
}

/// 调用状态条：显示当前步骤；等待超过 3 秒出现“取消”。
class TaskProgress extends StatefulWidget {
  const TaskProgress({
    super.key,
    required this.label,
    this.onCancel,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onCancel;
  final bool compact;

  @override
  State<TaskProgress> createState() => _TaskProgressState();
}

class _TaskProgressState extends State<TaskProgress> {
  Timer? _timer;
  bool _showCancel = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _showCancel = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: '正在${widget.label}',
      child: Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(widget.label, style: DreamType.small)),
          if (_showCancel && widget.onCancel != null)
            TextButton(onPressed: widget.onCancel, child: const Text('取消')),
        ],
      ),
    );
  }
}

/// 顶部“当前步骤”提示（调用时显示当前步骤）
class InlineHint extends StatelessWidget {
  const InlineHint(
    this.text, {
    super.key,
    this.icon = Icons.info_outline,
    this.color,
  });
  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? DreamColors.textDim;
    return Row(
      children: [
        Icon(icon, size: 14, color: c),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: DreamType.small)),
      ],
    );
  }
}

/// 数字统计块（样本量必须与统计同时显示）
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.value,
    required this.label,
    this.suffix,
    this.color = DreamColors.text,
  });

  final String value;
  final String label;
  final String? suffix;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: DreamType.pageTitle.copyWith(
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (suffix != null)
              Padding(
                padding: const EdgeInsets.only(left: 3),
                child: Text(suffix!, style: DreamType.small),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(label, style: DreamType.small),
      ],
    );
  }
}

/// 横向条形（统计页，替代 fl_chart 的高级效果）
class BarRow extends StatelessWidget {
  const BarRow({
    super.key,
    required this.label,
    required this.value,
    required this.max,
    this.color = DreamColors.dream,
    this.onTap,
  });

  final String label;
  final int value;
  final int max;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ratio = max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Row(
          children: [
            SizedBox(
              width: 88,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DreamType.body.copyWith(fontSize: 15),
              ),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Stack(
                  children: [
                    Container(height: 10, color: DreamColors.raised),
                    FractionallySizedBox(
                      widthFactor: ratio,
                      child: Container(height: 10, color: color),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 40,
              child: Text(
                '$value',
                textAlign: TextAlign.right,
                style: DreamType.small.copyWith(color: DreamColors.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 页面内分区（带间距）
class Section extends StatelessWidget {
  const Section({super.key, required this.child, this.title, this.padding});
  final String? title;
  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          padding ??
          const EdgeInsets.symmetric(
            horizontal: DreamSpace.pagePadding,
            vertical: 8,
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [if (title != null) SectionTitle(title!), child],
      ),
    );
  }
}

/// 面包屑提示（“已保存”等）
class Crumbs {
  static void show(BuildContext context, String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                error ? Icons.error_outline : Icons.check_circle_outline,
                size: 18,
                color: error ? DreamColors.error : DreamColors.success,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(message)),
            ],
          ),
        ),
      );
  }
}

/// 确认对话框
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  String? body,
  String confirmLabel = '确定',
  String cancelLabel = '取消',
  bool danger = false,
  Widget? extra,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (body != null) Text(body),
          if (extra != null) ...[const SizedBox(height: 12), extra],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(backgroundColor: DreamColors.error)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}
