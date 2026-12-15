import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/lin_yu.dart';
import '../services/app_scope.dart';

class AccountSwitch extends StatelessWidget {
  const AccountSwitch({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final host = ArchiveHost.maybeOf(context);
    if (host == null) return const SizedBox.shrink();
    final demo = host.scope.isDemo;
    final title = demo ? '返回个人档案' : '体验演示账号';
    Future<void> change() async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(demo ? '退出林屿的演示档案？' : '林屿的梦境档案'),
          content: SingleChildScrollView(
            child: Text(
              demo
                  ? '本次演示中新建的梦、录音和修改将在退出后清除。下次进入会重新加载完整的虚拟档案。已主动导出或分享的文件不会撤回。'
                  : '${LinYu.bio}\n\n48 场虚构的梦，配有睡前打点、人物和作品。可从「读梦 → 梦境画像」开始，点开图表回到原梦。\n\n仅在本机运行，AI 使用模拟结果，不使用你的密钥。退出后重置，请勿在这里保存私人内容。',
              style: DreamType.body,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(demo ? '退出演示' : '进入演示'),
            ),
          ],
        ),
      );
      if (ok == true && context.mounted) await host.toggle();
    }

    if (compact) {
      return TextButton.icon(
        onPressed: change,
        icon: const Icon(Icons.switch_account_outlined, size: 18),
        label: Text(title),
      );
    }
    return Material(
      color: DreamColors.card,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: change,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: CircleAvatar(
          backgroundColor: const Color(0xFF373959),
          child: demo
              ? const Text('屿', style: DreamType.section)
              : const Icon(
                  Icons.switch_account_outlined,
                  color: DreamColors.gold,
                ),
        ),
        title: Text(title, style: DreamType.body),
        subtitle: Text(
          demo ? '林屿 · 退出后重置演示数据' : '林屿 · 48 场虚构的梦，独立档案',
          style: DreamType.small,
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}
