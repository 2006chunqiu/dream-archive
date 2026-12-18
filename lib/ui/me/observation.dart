import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../core/time.dart';
import '../../services/app_scope.dart';
import '../sculpture.dart';
import '../widgets.dart';

Future<void> clockReminder(BuildContext context, String kind) async {
  final now = DateTime.now();
  final hour = kind == 'am'
      ? 7
      : kind == 'pm'
      ? 22
      : 10 + math.Random().nextInt(8);
  final initial = TimeOfDay(
    hour: hour,
    minute: kind == 'day' ? math.Random().nextInt(60) : 0,
  );
  final t = await showTimePicker(
    context: context,
    initialTime: initial,
    helpText: kind == 'day' ? '随机建议一个白天时刻，可修改' : '设置提醒时间',
  );
  if (t == null || !context.mounted) return;
  if (kind == 'day' && (t.hour < 9 || t.hour >= 20)) {
    Crumbs.show(context, '请选择 09:00 至 19:59 之间的时间');
    return;
  }
  if (!await confirmDialog(
        context,
        title: '交给系统时钟设置？',
        body:
            '${t.format(context)}${t.hour * 60 + t.minute <= now.hour * 60 + now.minute ? "（下一个可用时刻）" : ""}。请在系统时钟确认时间和响铃方式。修改或取消也在系统时钟中完成。',
        confirmLabel: '打开时钟',
      ) ||
      !context.mounted)
    return;
  bool ok = false;
  try {
    ok =
        await const MethodChannel('cn.dreamarchive.dream_archive/app_info')
            .invokeMethod<bool>('setMorningAlarm', {
              'hour': t.hour,
              'minute': t.minute,
              'kind': kind,
            }) ??
        false;
  } catch (_) {}
  if (!ok && context.mounted)
    Crumbs.show(context, '未找到支持的时钟，请在系统时钟中手动添加。', error: true);
}

class ObservationPage extends StatefulWidget {
  const ObservationPage({super.key});
  @override
  State<ObservationPage> createState() => _Obs();
}

class _Obs extends State<ObservationPage> {
  late final app = AppScope.of(context);
  List<Map<String, Object?>> signs = [], periods = [];
  bool busy = false, failed = false;
  int todayChecks = 0;
  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh([Future<void> Function()? job]) async {
    if (busy) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final today = DreamTime.todayKey();
      if (job != null) await job();
      await app.db.run(
        "UPDATE experiments SET status='finished' WHERE name='七日观察' AND status='active' AND end_date<?",
        [today],
      );
      signs = await app.db.query(
        """SELECT s.id,s.name,s.is_dream_sign,count(DISTINCT d.night_date) AS nights FROM symbols s JOIN dream_symbols l ON s.id=l.symbol_id JOIN dreams d ON d.id=l.dream_id
 WHERE d.is_sample=0 AND d.status='ready' GROUP BY s.id HAVING nights>=2 OR s.is_dream_sign=1 ORDER BY s.is_dream_sign DESC,nights DESC,s.name LIMIT 12""",
      );
      periods = await app.db.query("""SELECT e.*,
   (SELECT COUNT(*) FROM experiment_logs l WHERE l.experiment_id=e.id AND checks_done>0) AS days,
   (SELECT COUNT(*) FROM dreams d WHERE d.is_sample=0 AND d.status='ready' AND d.night_date BETWEEN e.start_date AND e.end_date) AS total,
   (SELECT COUNT(*) FROM dreams d WHERE d.is_sample=0 AND d.status='ready' AND d.is_lucid=1 AND d.night_date BETWEEN e.start_date AND e.end_date) AS lucid
   FROM experiments e WHERE name='七日观察' ORDER BY e.id DESC LIMIT 6""");
      todayChecks = periods.isEmpty
          ? 0
          : (await app.db.query(
                      'SELECT checks_done FROM experiment_logs WHERE experiment_id=? AND log_date=?',
                      [periods.first['id'], today],
                    )).firstOrNull?['checks_done']
                    as int? ??
                0;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> check(int value) async {
    final key = DreamTime.todayKey();
    final row = periods.first;
    if (key.compareTo(row['end_date'] as String) > 0) {
      await refresh();
      return;
    }
    await refresh(
      () => app.db.run(
        'INSERT INTO experiment_logs(experiment_id,log_date,checks_done) VALUES(?,?,?) ON CONFLICT(experiment_id,log_date) DO UPDATE SET checks_done=excluded.checks_done',
        [row['id'], key, value],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = periods.firstOrNull?['status'] == 'active';
    return Scaffold(
      appBar: StudioBar(Relic.lamp, title: const Text('清醒梦 · 七日观察')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const DCard(
            child: Text(
              '梦标是反复出现在你梦里的意象。白天有空时，回想一次刚才的经历，留意周围有没有熟悉的梦标。睡前想想，如果下次再见到它，你会注意到什么？',
            ),
          ),
          const SizedBox(height: 14),
          if (busy)
            const LinearProgressIndicator()
          else if (failed)
            TextButton(
              onPressed: () => refresh(),
              child: const Text('操作未完成，点此重试'),
            )
          else ...[
            const SectionTitle('我的梦标'),
            if (signs.isEmpty)
              const Text('还没有跨夜重复的意象。积累两夜以上的梦再来选择。', style: DreamType.small),
            Wrap(
              spacing: 8,
              children: [
                for (final s in signs)
                  FilterChip(
                    label: Text("${s['name']} · ${s['nights']} 夜"),
                    selected: s['is_dream_sign'] == 1,
                    onSelected: (v) => refresh(
                      () => app.symbols.toggleDreamSign(s['id'] as int, v),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (!active)
              FilledButton(
                onPressed: () => refresh(() async {
                  final n = DateTime.now();
                  await app.db.run(
                    "INSERT INTO experiments(name,start_date,end_date,status) VALUES('七日观察',?,?,'active')",
                    [
                      DreamTime.dateKey(n),
                      DreamTime.dateKey(DateTime(n.year, n.month, n.day + 6)),
                    ],
                  );
                }),
                child: const Text('从今天开始观察七天'),
              )
            else ...[
              FilledButton(
                onPressed: () => check(todayChecks + 1),
                child: Text('完成一次观察 · 今天 $todayChecks 次'),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: todayChecks == 0
                        ? null
                        : () => check(todayChecks - 1),
                    child: const Text('撤销一次'),
                  ),
                  TextButton(
                    onPressed: () async {
                      if (await confirmDialog(
                            context,
                            title: '结束本轮七日观察？',
                            body: '统计保留至今天。系统时钟中的提醒需单独取消。',
                          ) &&
                          mounted)
                        await refresh(
                          () => app.db.run(
                            "UPDATE experiments SET status='finished',end_date=? WHERE id=?",
                            [DreamTime.todayKey(), periods.first['id']],
                          ),
                        );
                    },
                    child: const Text('提前结束'),
                  ),
                ],
              ),
            ],
            if (!app.isDemo) ...[
              OutlinedButton(
                onPressed: () => clockReminder(context, 'day'),
                child: const Text('随机建议白天提醒时间'),
              ),
              TextButton(
                onPressed: () => clockReminder(context, 'pm'),
                child: const Text('设置睡前提醒'),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              '醒后可以在梦的详情中标记「梦中知道自己在做梦」。统计只反映归档情况，不能判断练习效果。',
              style: DreamType.small,
            ),
            for (final r in periods)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text("${r['start_date']} 至 ${r['end_date']}"),
                subtitle: Text(
                  "${r['status'] == 'active' ? '观察中' : '已结束'} · 已打卡 ${r['days']} 天 · 清醒梦 ${r['lucid']} / ${r['total']} 场",
                ),
              ),
          ],
        ],
      ),
    );
  }
}
