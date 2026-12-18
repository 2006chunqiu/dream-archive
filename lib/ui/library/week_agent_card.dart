import 'dart:convert';

import 'package:flutter/material.dart';

import '../../ai/weekly_agent.dart';
import '../../data/night_review.dart';
import '../../core/theme.dart';
import '../../services/app_scope.dart';
import '../record/draft_flow.dart' show ensureConsent;
import '../settings/ai_settings_page.dart';
import '../widgets.dart';

class WeekAgentCard extends StatefulWidget {
  const WeekAgentCard(this.review, {super.key});
  final NightReview review;
  @override
  State<WeekAgentCard> createState() => _AgentCard();
}

class _AgentCard extends State<WeekAgentCard> {
  late final app = AppScope.of(context);
  bool busy = false, cancel = false;
  String? status;
  List<String> facts = [];
  late Future<List<Map<String, Object?>>> history = app.misc.agentRuns();
  bool active() => mounted && !cancel;
  Future<void> run() async {
    if (busy) return;
    setState(() {
      busy = true;
      cancel = false;
      status = null;
      facts = [];
    });
    final plan = WeeklyAgent(widget.review);
    int? id;
    var state = 'stopped';
    try {
      final (cfg, key) = await app.configAndKey();
      if (!active()) return;
      if (!['deepseek', 'openai-compatible'].contains(cfg.provider) ||
          key == null ||
          key.trim().isEmpty ||
          !cfg.isConfigured) {
        if (await confirmDialog(
              context,
              title: '周报编排需要自接文本服务',
              body: '免费体验不含此实验。无需配置也能查看下方七夜统计。',
              confirmLabel: '服务设置',
            ) &&
            active()) {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => AiSettingsPage(slf: app)),
          );
        }
        return;
      }
      if (!await ensureConsent(context, 'text') || !active()) return;
      if (!await confirmDialog(
            context,
            title: '授权本次周报编排？',
            body:
                '将向 ${Uri.parse(cfg.baseUrl).host} 发送本周场数、夜数、情绪计数与匿名意象次数。不发送日期、意象名称、原文和打点。最多 4 次请求，可能按服务商标准计费。',
            confirmLabel: '开始',
          ) ||
          !active())
        return;
      id = await app.misc.startAgentRun('weekly');
      await plan.run((input) {
        if (active())
          setState(() => status = '正在规划第 ${plan.steps.length + 1} 步…');
        return app.client.chat(
          cfg: cfg,
          apiKey: key,
          system: WeeklyAgent.prompt,
          user: input,
          feature: 'weekly_agent',
          temperature: 0,
          maxTokens: 140,
        );
      }, active);
      if (plan.reason == '周报已生成') {
        facts = plan.facts;
        state = 'done';
      }
      status = plan.reason;
    } catch (_) {
      state = 'failed';
      status = plan.reason = cancel ? '已取消' : '服务未完成，七夜统计仍可使用';
    } finally {
      if (id != null) {
        try {
          await app.misc.finishAgentRun(
            id,
            status: state,
            stopReason: plan.reason,
            steps: [
              for (final k in plan.steps) {'tool': k},
            ],
          );
        } catch (_) {
          status = '运行轨迹未保存';
        }
      }
      if (mounted)
        setState(() {
          busy = false;
          history = app.misc.agentRuns();
        });
    }
  }

  String trace(Object? json) {
    try {
      final list = jsonDecode(json as String) as List;
      return list
          .map((e) => WeeklyAgent.tools[e['tool']] ?? '未知步骤')
          .join(' → ');
    } catch (_) {
      return '轨迹无法读取';
    }
  }

  @override
  Widget build(BuildContext context) => DCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('七夜周报 · AI 编排', style: DreamType.section),
        const Text(
          '自接文本服务限定。模型选择统计角度，本机计算每个数字。只保留步骤与停止原因。',
          style: DreamType.small,
        ),
        if (status != null) Text(status!),
        for (final f in facts)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(f)),
        if (!busy)
          TextButton(onPressed: run, child: const Text('生成本周报告'))
        else
          TextButton(
            onPressed: cancel
                ? null
                : () => setState(() {
                    cancel = true;
                    status = '当前请求结束后停止';
                  }),
            child: const Text('取消'),
          ),
        FutureBuilder<List<Map<String, Object?>>>(
          future: history,
          builder: (_, snap) {
            final list =
                snap.data?.where((r) => r['kind'] == 'weekly').toList() ?? [];
            if (list.isEmpty) return const SizedBox.shrink();
            return ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('运行回放'),
              children: [
                for (final r in list)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(trace(r['steps_json'])),
                    subtitle: Text(
                      "${r['started_at']} · ${r['stop_reason'] ?? '未正常结束'}",
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
}
