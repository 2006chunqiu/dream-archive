import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../core/time.dart';
import '../../data/night_review.dart';
import '../../services/app_scope.dart';
import '../record/pre_sleep_page.dart';
import '../sculpture.dart';
import '../widgets.dart';
import 'dream_detail.dart';
import 'week_agent_card.dart';

class WeekPage extends StatefulWidget {
  const WeekPage({super.key});
  @override
  State<WeekPage> createState() => _WeekPageState();
}

class _WeekPageState extends State<WeekPage> {
  final now = DreamTime.nightOf(DateTime.now());
  int offset = 0;
  String? date, image, mood;
  late Future<NightReview> data = _fetch();
  Future<NightReview> _fetch() => NightReview.load(
    AppScope.of(context).dreams,
    DateTime(now.year, now.month, now.day - offset * 7),
  );
  void _turn(int delta) => setState(() {
    offset += delta;
    date = image = mood = null;
    data = _fetch();
  });
  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) _turn(0);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: StudioBar(Relic.books, title: const Text('七夜回顾')),
    body: FutureBuilder<NightReview>(
      future: data,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => _turn(0),
              child: const Text('读取失败，点此重试'),
            ),
          );
        }
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final r = snap.requireData;
        final counts = r.counts, peak = counts.reduce(math.max);
        final visible = r.matching(key: date, image: image, mood: mood);
        final filter = date != null || image != null || mood != null;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 44),
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: '前七夜',
                  onPressed: () => _turn(1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    '${r.keys.first}  —  ${r.keys.last.substring(5)}',
                    style: DreamType.body,
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: '后七夜',
                  onPressed: offset > 0 ? () => _turn(-1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            DCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${r.nights} 夜  ·  ${r.dreams.length} 场梦',
                    style: DreamType.pageTitle.copyWith(
                      color: DreamColors.gold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text('只统计个人已归档的梦。点日期查看当晚。', style: DreamType.small),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      for (var i = 0; i < 7; i++)
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(
                              () => date = date == r.keys[i] ? null : r.keys[i],
                            ),
                            borderRadius: BorderRadius.circular(10),
                            child: Column(
                              children: [
                                Text('${counts[i]}', style: DreamType.small),
                                SizedBox(
                                  height: 83,
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: TweenAnimationBuilder<double>(
                                      duration:
                                          MediaQuery.disableAnimationsOf(
                                            context,
                                          )
                                          ? Duration.zero
                                          : const Duration(milliseconds: 540),
                                      tween: Tween(
                                        begin: 0,
                                        end: counts[i] / math.max(1, peak),
                                      ),
                                      curve: Curves.easeOutCubic,
                                      builder: (_, value, _) => Container(
                                        width: 16,
                                        height: 4 + 74 * value,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          color: date == r.keys[i]
                                              ? DreamColors.gold
                                              : counts[i] == 0
                                              ? DreamColors.raised
                                              : DreamColors.dream,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  r.keys[i].substring(8),
                                  style: DreamType.small.copyWith(
                                    color: date == r.keys[i]
                                        ? DreamColors.gold
                                        : null,
                                  ),
                                ),
                                const SizedBox(height: 6),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            if (r.dreams.isNotEmpty && !AppScope.of(context).isDemo) ...[
              WeekAgentCard(r, key: ValueKey(r)),
              const SizedBox(height: 16),
            ],
            if (r.moods.isNotEmpty) ...[
              const SectionTitle('梦里的情绪'),
              Wrap(
                spacing: 8,
                children: [
                  for (final e in r.moods.entries)
                    FilterChip(
                      label: Text('${e.key}  ${e.value}'),
                      selected: mood == e.key,
                      onSelected: (v) =>
                          setState(() => mood = v ? e.key : null),
                    ),
                ],
              ),
            ],
            if (r.images.isNotEmpty) ...[
              const SizedBox(height: 10),
              const SectionTitle('常见意象'),
              Wrap(
                spacing: 8,
                children: [
                  for (final e in r.images.entries.take(10))
                    FilterChip(
                      label: Text('${e.key}  ${e.value.length}'),
                      selected: image == e.key,
                      onSelected: (v) =>
                          setState(() => image = v ? e.key : null),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            SectionTitle(
              '回看原梦  ·  ${visible.length}',
              trailing: filter
                  ? TextButton(
                      onPressed: () =>
                          setState(() => date = image = mood = null),
                      child: const Text('清空筛选'),
                    )
                  : null,
            ),
            if (visible.isEmpty)
              Text(
                r.dreams.isEmpty
                    ? '这七夜还没有归档的梦。可以翻到前七夜，或补记当天的经历。'
                    : '没有同时符合这些条件的梦。',
                style: DreamType.small,
              ),
            for (final d in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: DCard(
                  onTap: () => _open(DreamDetailPage(dreamId: d.id)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${DreamTime.dateFromKey(d.nightDate)}  ·  ${d.moodEnum?.label ?? "未标情绪"}',
                        style: DreamType.small,
                      ),
                      const SizedBox(height: 6),
                      Text(d.title ?? '未命名的梦', style: DreamType.section),
                      Text(
                        d.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DreamType.dreamBody,
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 14),
            const SectionTitle('白天留下的片段'),
            for (final key in r.keys.reversed)
              if (date == null || date == key)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Text(key.substring(5), style: DreamType.small),
                  title: Text(
                    r.notes[key] ?? '补记当天经历',
                    style: r.notes[key] == null
                        ? DreamType.small
                        : DreamType.body,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(PreSleepPage(initialDate: key)),
                ),
          ],
        );
      },
    ),
  );
}
