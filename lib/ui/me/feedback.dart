import 'dart:convert';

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
  List<String> entries = [];
  bool consent = false, busy = false;
  final device = TextEditingController(), seconds = TextEditingController();
  bool? finished;
  String outcome = '未测试';
  Future<void> persist(List<String> next) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (next.isEmpty) {
        await app.db.run("DELETE FROM app_settings WHERE key='local_feedback'");
      } else {
        await app.settings.set('local_feedback', jsonEncode(next));
      }
      if (mounted) setState(() => entries = next);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool ready = false;
  @override
  void initState() {
    super.initState();
    app.settings.get('local_feedback').then((v) {
      if (mounted)
        setState(() {
          if (v != null && v.trim().isNotEmpty) {
            try {
              entries = (jsonDecode(v) as List).cast<String>().toList();
            } catch (_) {
              entries = [v];
            }
          }
          ready = true;
        });
    });
  }

  @override
  void dispose() {
    device.dispose();
    seconds.dispose();
    controller.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (rating == 0 || controller.text.trim().isEmpty) {
      Crumbs.show(context, '请先评分并填写体验', error: true);
      return;
    }
    if (!consent) {
      Crumbs.show(context, '请先确认同意保留匿名反馈。', error: true);
      return;
    }
    final time = double.tryParse(seconds.text.trim());
    if (seconds.text.trim().isNotEmpty &&
        (time == null || time <= 0 || !time.isFinite)) {
      Crumbs.show(context, '请输入实际耗时秒数或留空。', error: true);
      return;
    }
    final msg = [
      '梦境档案员 ${AppInfo.version} · ${app.isDemo ? "演示" : "个人"}模式',
      '${DateTime.now().toIso8601String().substring(0, 16).replaceAll("T", " ")} · $area · $rating / 5',
      if (device.text.trim().isNotEmpty) '设备　${device.text.trim()}',
      if (time != null) '安装至记梦页　$time 秒',
      '主线　${finished == null
          ? "未测试"
          : finished!
          ? "完成"
          : "未完成"}　异常恢复　$outcome',
      controller.text.trim(),
      '已同意本机匿名留存',
    ].join('\n');
    await persist([msg, ...entries]);
    if (!mounted) return;
    setState(() {
      controller.clear();
      device.clear();
      seconds.clear();
      rating = 0;
      consent = false;
      finished = null;
      outcome = '未测试';
    });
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
          '每次单独保存，测试设备与耗时可留空。请勿填写真实姓名、联系方式、密钥或梦的原文。退出演示后该账号内的反馈将清除。',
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
        TextField(
          controller: device,
          maxLength: 60,
          decoration: const InputDecoration(labelText: '机型及系统版本（可选）'),
        ),
        TextField(
          controller: seconds,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: '安装到记梦页耗时（秒，可选）'),
        ),
        const SizedBox(height: 12),
        const Text('录入、保存与再次查看', style: DreamType.label),
        Wrap(
          spacing: 6,
          children: [
            for (final v in const <bool?>[null, true, false])
              ChoiceChip(
                label: Text(
                  v == null
                      ? '未测试'
                      : v
                      ? '完成'
                      : '未完成',
                ),
                selected: finished == v,
                onSelected: (_) => setState(() => finished = v),
              ),
          ],
        ),
        const Text('异常后恢复', style: DreamType.label),
        Wrap(
          spacing: 6,
          children: [
            for (final v in ['未测试', '已恢复', '未恢复'])
              ChoiceChip(
                label: Text(v),
                selected: outcome == v,
                onSelected: (_) => setState(() => outcome = v),
              ),
          ],
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: consent,
          onChanged: (v) => setState(() => consent = v == true),
          title: const Text('我同意匿名保存在本机。复制给他人前需另征同意。', style: DreamType.small),
        ),
        FilledButton(
          onPressed: ready && !busy ? save : null,
          child: const Text('保存并预览'),
        ),
        const SizedBox(height: 18),
        Text('本机反馈　${entries.length} 份', style: DreamType.section),
        for (final (i, msg) in entries.indexed) ...[
          const SizedBox(height: 12),
          DCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(msg, style: DreamType.body),
                Wrap(
                  children: [
                    TextButton(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: msg));
                        if (context.mounted) Crumbs.show(context, '已复制这份反馈。');
                      },
                      child: const Text('复制反馈'),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () async {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  title: const Text('删除这份反馈？'),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(c, false),
                                      child: const Text('取消'),
                                    ),
                                    FilledButton(
                                      onPressed: () => Navigator.pop(c, true),
                                      child: const Text('删除'),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed == true && mounted)
                                await persist([...entries]..removeAt(i));
                            },
                      child: const Text('删除'),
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
