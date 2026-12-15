import 'sculpture.dart';

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/notices.dart';
import '../core/theme.dart';
import 'widgets.dart';

/// 通用页面骨架：页面标题 22sp，滚动内容，可选动作按钮。
///
/// 所有二级页面共用，保证侧边距 16dp 与栅格 4dp 一致。
class DPage extends StatelessWidget {
  const DPage({
    super.key,
    required this.title,
    this.relic = Relic.books,
    required this.child,
    this.actions = const [],
    this.bottom,
    this.scrollable = true,
    this.subtitle,
  });

  final Relic relic;
  final String title;
  final Widget child;
  final List<Widget> actions;
  final Widget? bottom;
  final bool scrollable;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: StudioBar(
        relic,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: DreamType.pageTitle),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(subtitle!, style: DreamType.small),
              ),
          ],
        ),
        actions: actions,
      ),
      body: scrollable
          ? ListView(
              padding: const EdgeInsets.fromLTRB(
                DreamSpace.pagePadding,
                8,
                DreamSpace.pagePadding,
                32,
              ),
              children: [child],
            )
          : Padding(
              padding: const EdgeInsets.fromLTRB(
                DreamSpace.pagePadding,
                8,
                DreamSpace.pagePadding,
                0,
              ),
              child: child,
            ),
      bottomNavigationBar: bottom == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  DreamSpace.pagePadding,
                  8,
                  DreamSpace.pagePadding,
                  12,
                ),
                child: bottom,
              ),
            ),
    );
  }
}

/// 返回“记梦”标签页（S22/E17/E18 等关怀提示的返回入口）。
void goToRecordTab(BuildContext context) => goToTab(context, 0);

/// 退回到根页面，再把底部导航切到指定标签页。
///
/// shell 在导航栏外层包了 [TabSwitcherScope]，二级页面据此切换标签，
/// 不直接依赖 shell 的内部状态。
void goToTab(BuildContext context, int index) {
  final switcher = TabSwitcherScope.maybeOf(context);
  Navigator.of(context).popUntil((r) => r.isFirst);
  switcher?.call(index);
}

/// 包在导航栏外层，向子树暴露“切换标签页”能力。
class TabSwitcherScope extends StatelessWidget {
  const TabSwitcherScope({
    super.key,
    required this.switchTab,
    required this.child,
  });

  final void Function(int index) switchTab;
  final Widget child;

  static void Function(int)? maybeOf(BuildContext context) =>
      _TabSwitcherProvider.maybeOf(context);

  @override
  Widget build(BuildContext context) =>
      _TabSwitcherProvider(switchTab: switchTab, child: child);
}

class _TabSwitcherProvider extends InheritedWidget {
  const _TabSwitcherProvider({required this.switchTab, required super.child});
  final void Function(int index) switchTab;

  static void Function(int)? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_TabSwitcherProvider>()
      ?.switchTab;

  @override
  bool updateShouldNotify(_TabSwitcherProvider oldWidget) =>
      oldWidget.switchTab != switchTab;
}

/// 常用的“空状态 + 动作”块（居中版）
class EmptyBlock extends StatelessWidget {
  const EmptyBlock({
    super.key,
    required this.notice,
    this.onPrimary,
    this.onSecondary,
    this.extra,
  });

  final DreamNotice notice;
  final VoidCallback? onPrimary;
  final VoidCallback? onSecondary;

  /// 空状态下方的附加内容（例如“查看示例梦”入口）。
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NoticeView(
            notice: notice,
            onPrimary: onPrimary,
            onSecondary: onSecondary,
          ),
          ?extra,
        ],
      ),
    );
  }
}

/// 一行“标签 - 值”，用于详情页信息区。
class KeyValueRow extends StatelessWidget {
  const KeyValueRow({
    super.key,
    required this.label,
    required this.value,
    this.mono = false,
  });

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 96, child: Text(label, style: DreamType.small)),
          Expanded(
            child: Text(
              value,
              style: DreamType.body.copyWith(
                fontSize: 15,
                fontFamily: mono ? 'monospace' : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 情绪选择芯片（受控枚举）。
class MoodChips extends StatelessWidget {
  const MoodChips({super.key, required this.selected, required this.onChanged});

  final Mood? selected;
  final ValueChanged<Mood?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final m in Mood.values)
          ChoiceChip(
            label: Text(m.label),
            selected: selected == m,
            onSelected: (on) => onChanged(on ? m : null),
          ),
      ],
    );
  }
}

/// 情绪强度 1-5（可点选圆点）
class IntensityPicker extends StatelessWidget {
  const IntensityPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 1; i <= 5; i++)
          Semantics(
            button: true,
            selected: value == i,
            label: '情绪强度 $i',
            child: InkResponse(
              onTap: () => onChanged(i),
              radius: 24,
              child: SizedBox(
                width: DreamSpace.minTap,
                height: DreamSpace.minTap,
                child: Center(
                  child: Icon(
                    i <= value ? Icons.circle : Icons.circle_outlined,
                    size: 16,
                    color: i <= value ? DreamColors.dream : DreamColors.textDim,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 加载占位（保持页面结构，不闪烁空白）。
class LoadingBox extends StatelessWidget {
  const LoadingBox({super.key, this.height = 120});
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: const Center(child: CircularProgressIndicator()),
    );
  }
}

/// 把匹配关键词高亮（搜索页用）。
class HighlightedText extends StatelessWidget {
  const HighlightedText(
    this.text, {
    super.key,
    required this.keyword,
    this.style,
    this.maxLines = 3,
  });

  final String text;
  final String keyword;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final base = style ?? DreamType.body;
    final kw = keyword.trim();
    if (kw.isEmpty) {
      return Text(
        text,
        style: base,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
      );
    }
    final spans = <TextSpan>[];
    var cursor = 0;
    while (cursor < text.length) {
      final idx = text.indexOf(kw, cursor);
      if (idx < 0) {
        spans.add(TextSpan(text: text.substring(cursor)));
        break;
      }
      if (idx > cursor) spans.add(TextSpan(text: text.substring(cursor, idx)));
      spans.add(
        TextSpan(
          text: text.substring(idx, idx + kw.length),
          style: const TextStyle(
            color: DreamColors.moon,
            fontWeight: FontWeight.w700,
            backgroundColor: Color(0x225EC8C0),
          ),
        ),
      );
      cursor = idx + kw.length;
    }
    return Text.rich(
      TextSpan(style: base, children: spans),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}
