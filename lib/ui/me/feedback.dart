import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../core/app_info.dart';
import '../../services/app_scope.dart';
import '../sculpture.dart';
import '../widgets.dart';

class FeedbackPage extends StatefulWidget {
  const FeedbackPage({super.key});
  @override
  State<FeedbackPage> createState() => _FeedbackState();
}

class _FeedbackState extends State<FeedbackPage> {
  late final app = AppScope.of(context);
  final controller = TextEditingController();
  int rating = 0;
  String area = '记梦';
  String saved = '';
  bool ready = false;
  @override
  void initState() {
    super.initState();
    app.settings.get('local_feedback').then((v) {
      if (mounted)
        setState(() {
          saved = v ?? '';
          ready = true;
        });
    });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (rating == 0 || controller.text.trim().isEmpty) {
      Crumbs.show(context, '请先评分并填写体验', error: true);
      return;
    }
    final msg =
        '梦境档案员 ${AppInfo.version} · ${app.isDemo ? "演示" : "个人"}模式\n${DateTime.now().toIso8601String().substring(0, 10)} · $area · $rating / 5\n${controller.text.trim()}';
    await app.settings.set('local_feedback', msg);
    if (!mounted) return;
    setState(() => saved = msg);
    Crumbs.show(context, '已保存在本机，未发送');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: StudioBar(Relic.lamp, title: const Text('试用反馈')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('哪一步最需要改进？', style: DreamType.section),
        const SizedBox(height: 10),
        const Text(
          '只保留最近一份反馈。请勿填写真实姓名、联系方式、密钥或梦的原文。退出演示后该账号内的反馈将清除。',
          style: DreamType.small,
        ),
        Wrap(
          spacing: 6,
          children: [
            for (final s in ['记梦', '查找', '梦境画像', '读梦', '创作', '其他'])
              ChoiceChip(
                label: Text(s),
                selected: area == s,
                onSelected: (_) => setState(() => area = s),
              ),
          ],
        ),
        Wrap(
          children: [
            for (int i = 1; i <= 5; i++)
              IconButton(
                tooltip: '$i 分',
                onPressed: () => setState(() => rating = i),
                icon: Icon(
                  i <= rating ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: DreamColors.gold,
                ),
              ),
          ],
        ),
        TextField(
          controller: controller,
          maxLength: 400,
          minLines: 3,
          maxLines: 6,
          decoration: const InputDecoration(hintText: '你想做什么？遇到了什么？希望怎样改进？'),
        ),
        FilledButton(
          onPressed: ready ? save : null,
          child: const Text('保存并预览'),
        ),
        if (saved.isNotEmpty) ...[
          const SizedBox(height: 18),
          DCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(saved, style: DreamType.body),
                Wrap(
                  children: [
                    TextButton(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: saved));
                        if (context.mounted)
                          Crumbs.show(context, '已复制，请自行选择是否交给开发者');
                      },
                      child: const Text('复制反馈'),
                    ),
                    TextButton(
                      onPressed: () async {
                        await app.db.run(
                          'DELETE FROM app_settings WHERE key=?',
                          ['local_feedback'],
                        );
                        if (mounted)
                          setState(() {
                            controller.clear();
                            saved = '';
                            rating = 0;
                          });
                      },
                      child: const Text('删除反馈'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}
