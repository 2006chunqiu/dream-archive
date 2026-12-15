import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/app_scope.dart';
import 'library/dream_detail.dart';
import 'library/week_page.dart';

import 'create/dream_create.dart';
import 'read/knowledge_page.dart';
import 'read/profile_page.dart';

/// 直接进入现有流程，不另做一套静态展示页。
class DemoTour extends StatelessWidget {
  const DemoTour({super.key});
  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    if (!scope.isDemo) return const SizedBox.shrink();
    return TextButton.icon(
      onPressed: () => _open(context, scope),
      icon: const Icon(Icons.explore_outlined, size: 19),
      label: const Text('演示路线  ·  从一场梦开始'),
    );
  }

  Future<void> _open(BuildContext context, AppScope scope) async {
    const stops = [
      (Icons.headphones_rounded, '回到海上图书馆', '回听合成朗读，查看追问与同日经历'),
      (Icons.blur_circular, '看林屿的画像', '切换 30 夜与全部，查看「海」的原话'),
      (Icons.auto_graph, '回顾最近七夜', '观察同夜两场梦，按情绪筛选'),
      (Icons.hub_outlined, '探索知识图谱', '查找资料卡、收藏和出处'),
      (Icons.route_outlined, '续写这场梦', '本机模拟三种结局，可选择保存'),
      (Icons.style_outlined, '制作梦境卡片', '编辑卡片，复核脱敏结果后再决定是否分享'),
    ];
    final index = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('林屿的演示路线', style: DreamType.pageTitle),
              const SizedBox(height: 8),
              const Text(
                '人物与日记均为虚构。录音使用合成朗读，AI 环节由本地脚本模拟。',
                style: DreamType.small,
              ),
              const SizedBox(height: 12),
              for (int i = 0; i < stops.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(stops[i].$1, color: DreamColors.moon),
                  title: Text(stops[i].$2, style: DreamType.body),
                  subtitle: Text(stops[i].$3, style: DreamType.small),
                  trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                  onTap: () => Navigator.pop(ctx, i),
                ),
              const Divider(),
              const Text(
                '要试录一场新梦，点底部「记梦」。要还原演示数据，从「我的」退出后再进入。',
                style: DreamType.small,
              ),
            ],
          ),
        ),
      ),
    );
    if (index == null || !context.mounted) return;
    if (index == 0 || index == 4 || index == 5) {
      final first = await scope.dreams.byId(1);
      if (!context.mounted) return;
      if (first == null || first.title != '海上图书馆') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('首场演示梦已删除或修改。退出并重新进入演示可还原。')),
        );
        return;
      }
    }
    if (!context.mounted) return;
    final page = switch (index) {
      0 => const DreamDetailPage(dreamId: 1),
      1 => const ProfilePage(),
      2 => const WeekPage(),
      3 => const KnowledgePage(),
      4 => const ContinuationStartPage(dreamId: 1),
      _ => const CardComposePage(dreamId: 1),
    };
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (context.mounted) scope.queueVersion.value++;
  }
}
