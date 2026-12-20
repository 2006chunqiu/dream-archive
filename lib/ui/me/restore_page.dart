import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/app_scope.dart';
import '../../data/restore.dart';
import '../sculpture.dart';
import '../widgets.dart';

class RestorePage extends StatefulWidget {
  const RestorePage({super.key});
  @override
  State<RestorePage> createState() => _RestoreState();
}

class _RestoreState extends State<RestorePage> {
  LocalCopy? copy;
  String? message;
  bool busy = false;
  Future<void> choose() async {
    setState(() {
      busy = true;
      copy = null;
      message = null;
    });
    try {
      final files = await const MethodChannel(
        'cn.dreamarchive.dream_archive/app_info',
      ).invokeMapMethod<String, Uint8List>('openArchive');
      if (files != null) copy = LocalCopy.parse(files);
    } catch (_) {
      message = '无法读取。请检查是否为本版导出的个人 ZIP、文件是否完整，或是否超过限制。档案未变动。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> restore() async {
    final scope = AppScope.of(context);
    if (scope.isDemo || copy == null || busy) return;
    setState(() {
      message = null;
      busy = true;
    });
    try {
      await copy!.apply(scope.db, scope.storage);
      scope.queueVersion.value++;
      if (mounted) {
        Crumbs.show(context, '已恢复个人档案');
        Navigator.pop(context);
      }
    } catch (e) {
      message = e is StateError && e.message == 'nonempty'
          ? '当前已有个人内容，未覆盖。请在空白的个人档案中恢复。'
          : '恢复未完成，已回滚。请检查剩余空间和备份是否完整。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: StudioBar(Relic.books, title: const Text('恢复个人档案')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const DCard(
            child: Text(
              '仅在空白个人档案中，选择自己从 0.6.0 或 0.7.0 导出的 ZIP（格式 4）。文件未加密，请妥善保管。解压后最多 24 MiB，录音不超过 1020 段。\n\n恢复梦、随包录音、追问、意象、人物、睡前打点、连载及作品文字。不恢复解读历史、七日打卡、授权、密钥、试用反馈和系统设置。未完成的梦转为待校对，不自动联网。',
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: busy ? null : choose,
            icon: const Icon(Icons.folder_open),
            label: const Text('选择备份文件'),
          ),
          if (busy) const LinearProgressIndicator(),
          if (message != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(message!),
            ),
          if (copy != null) ...[
            const SizedBox(height: 20),
            DCard(
              child: Text(
                '恢复预览\n\n${copy!.dreams.length} 场梦   ·   ${copy!.clips.length} 段录音\n${copy!.other["pre_sleep"]!.length} 次睡前打点   ·   ${copy!.creations.length} 件作品\n${copy!.other["series"]!.length} 个连载',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: busy ? null : restore,
              child: const Text('确认恢复到空白档案'),
            ),
          ],
        ],
      ),
    ),
  );
}
