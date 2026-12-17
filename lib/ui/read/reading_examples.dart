import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../sculpture.dart';
import '../widgets.dart';

/// Frozen public examples. Never queries an account, service or credential store.
class ReadingExamples extends StatefulWidget {
  const ReadingExamples({super.key});
  @override
  State<ReadingExamples> createState() => _ReadingExamplesState();
}

class _ReadingExamplesState extends State<ReadingExamples> {
  late final data = rootBundle
      .loadString('assets/demo/reading_samples.json')
      .then((s) => (jsonDecode(s) as List).cast<Map<String, dynamic>>());
  int selected = 0;
  int variant = 0;
  final controller = ScrollController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void pick(int index, int mode) {
    if (controller.hasClients) controller.jumpTo(0);
    setState(() {
      selected = index;
      variant = mode;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: StudioBar(Relic.orbit, title: const Text('DeepSeek 实测回放')),
    body: SafeArea(
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: data,
        builder: (context, state) {
          if (state.hasError)
            return const Center(child: Text('实测样本读取失败，请重新打开。'));
          if (!state.hasData)
            return const Center(child: CircularProgressIndicator());
          final examples = state.data!;
          final choices = examples[selected]['versions'] as List;
          final item = choices[variant] as Map;
          final sections = (item['sections'] as List).cast<Map>();
          final sources = item['materials'] as Map;
          final lead = sections.firstWhere(
            (e) => e['id'] == 'link',
            orElse: () => sections.first,
          );
          return ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
            children: [
              const Text('林屿的虚拟档案 · 2026 年 12 月 17 日', style: DreamType.small),
              const SizedBox(height: 6),
              const Text(
                '以下是 deepseek-flash 的实际回复，已随应用保存。查看时不联网、不扣费。样本保留当时的材料，不随演示档案变化。',
                style: DreamType.small,
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<int>(
                initialValue: selected,
                decoration: const InputDecoration(labelText: '选择一场梦'),
                isExpanded: true,
                items: [
                  for (int i = 0; i < examples.length; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Text(examples[i]['dream'] as String),
                    ),
                ],
                onChanged: (i) {
                  if (i != null) pick(i, 0);
                },
              ),
              if (choices.length > 1) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  children: [
                    for (int i = 0; i < choices.length; i++)
                      ChoiceChip(
                        label: Text(choices[i]['label'] as String),
                        selected: variant == i,
                        onSelected: (_) => pick(selected, i),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text(
                (sources['P1']['片段'] as String).split('\n').first,
                style: DreamType.body.copyWith(height: 1.65),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  const DPill('AI 生成 · 假说', color: DreamColors.moon),
                  DPill('${sources.length} 项材料'),
                  DPill('${sections.length} 个视角'),
                  DPill('${((item['ms'] as int) / 1000).toStringAsFixed(1)} 秒'),
                ],
              ),
              const SizedBox(height: 12),
              DCard(
                border: DreamColors.moon.withValues(alpha: .55),
                child: section(lead, sources),
              ),
              const SizedBox(height: 16),
              Text(
                '核对笔记',
                style: DreamType.body.copyWith(color: DreamColors.gold),
              ),
              const SizedBox(height: 4),
              Text(
                item['note'] as String,
                style: DreamType.small.copyWith(height: 1.6),
              ),
              const SizedBox(height: 18),
              const Text('其余视角', style: DreamType.section),
              for (final row in sections.where((row) => row != lead)) ...[
                const SizedBox(height: 8),
                DCard(
                  padding: EdgeInsets.zero,
                  child: ExpansionTile(
                    key: ValueKey('$selected.$variant.${row['id']}'),
                    title: Text(row['title'] as String, style: DreamType.body),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [section(row, sources, headline: false)],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              const Text(
                '点来源标签查看当时传给模型的片段。编号只表示材料来源，解读仍可能有误。',
                style: DreamType.small,
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget section(Map row, Map sources, {bool headline = true}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (headline) ...[
        Text(
          row['title'] as String,
          style: DreamType.section.copyWith(color: DreamColors.moon),
        ),
        const SizedBox(height: 8),
      ],
      SelectableText(
        row['text'] as String,
        style: DreamType.body.copyWith(height: 1.68),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 6,
        children: [
          for (final id in row['refs'] as List)
            ActionChip(
              label: Text(
                '$id · ${sources[id]['类型']}',
                style: const TextStyle(fontSize: 12),
              ),
              avatar: const Icon(Icons.menu_book_outlined, size: 14),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (ctx) => SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '$id · ${sources[id]['类型']}',
                          style: DreamType.section,
                        ),
                        const SizedBox(height: 8),
                        for (final field in ['夜晚', '片段', '范围', '限制', '用途'])
                          if (sources[id][field] != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: SelectableText(
                                sources[id][field] as String,
                                style: field == '片段'
                                    ? DreamType.body.copyWith(height: 1.6)
                                    : DreamType.small,
                              ),
                            ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('返回解读'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ],
  );
}
