import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../services/update_service.dart';

/// 发现新版本时的提示框。
///
/// 行为约定：
/// - 只引导用户到浏览器下载，不做静默安装（普通应用没有 INSTALL_PACKAGES 权限）；
/// - 下载地址可复制，便于在电脑上取包再传输；
/// - 用户可“稍后再说”，本次不打扰（下次启动仍会检查）。
Future<bool> showUpdateDialog(
  BuildContext context, {
  required UpdateInfo info,
  required String currentName,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => AlertDialog(
      backgroundColor: DreamColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DreamSpace.cardRadius),
      ),
      title: Row(
        children: [
          const Icon(
            Icons.system_update_alt,
            color: DreamColors.dream,
            size: 22,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text('发现新版本 ${info.versionName}', style: DreamType.section),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '当前版本 $currentName'
            '${info.sizeText.isEmpty ? '' : ' · 新版本 ${info.sizeText}'}',
            style: DreamType.small,
          ),
          if (info.sha256.isNotEmpty) ...[
            const SizedBox(height: 4),
            SelectableText(
              'SHA-256  ${info.sha256.substring(0, info.sha256.length.clamp(0, 16))}…',
              style: DreamType.small.copyWith(fontSize: 11),
            ),
          ],
          if (info.notes.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DreamColors.raised,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(info.notes.trim(), style: DreamType.body),
            ),
          ],
          const SizedBox(height: 12),
          Text('安装包会保留你已有的梦和录音。如果浏览器提示「未知来源」，允许一次即可。', style: DreamType.small),
        ],
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: info.url));
            if (!ctx.mounted) return;
            ScaffoldMessenger.of(ctx)
                .showSnackBar(const SnackBar(content: Text('下载地址已复制')));
          },
          child: const Text('复制下载地址'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('稍后再说'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('去下载'),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// 检查结果三态提示（供「我的」页手动检查使用）。
void showUpdateCheckResult(
  BuildContext context,
  UpdateCheckResult result, {
  required UpdateInfo? latest,
}) {
  final messenger = ScaffoldMessenger.of(context);
  if (result.failed) {
    messenger.showSnackBar(SnackBar(content: Text('检查更新失败：${result.error}')));
    return;
  }
  if (latest == null || !result.hasUpdate) {
    messenger.showSnackBar(const SnackBar(content: Text('已是最新版本')));
  }
}
