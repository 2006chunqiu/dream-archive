import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/app_scope.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../sculpture.dart';
import '../widgets.dart';
import '../library/dream_detail.dart';

class YearSummary {
  YearSummary(this.year, List<Dream> all) {
    for (final d in all) {
      if (d.isSample ||
          d.status != DreamStatus.ready ||
          !d.nightDate.startsWith('$year-'))
        continue;
      final m = int.tryParse(d.nightDate.substring(5, 7)) ?? 0;
      if (m < 1 || m > 12) continue;
      months[m - 1]++;
      nights.add(d.nightDate);
      final mood = d.moodEnum?.label;
      if (mood != null) moods[mood] = (moods[mood] ?? 0) + 1;
      count++;
    }
  }
  final String year;
  final months = List<int>.filled(12, 0);
  final moods = <String, int>{};
  final nights = <String>{};
  int count = 0;
}

class Retrospective extends StatefulWidget {
  const Retrospective({super.key});
  @override
  State<Retrospective> createState() => _Overview();
}

class _Overview extends State<Retrospective> {
  late final app = AppScope.of(context);
  final card = GlobalKey();
  List<Dream> all = [];
  Map<int, String> titles = {};
  Map<String, List<Dream>> motifs = {};
  String? year;
  bool loading = true, failed = false, series = false, sharing = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  Future<void> load() async {
    try {
      final dreams = await app.dreams.list(readyOnly: true, limit: -1);
      dreams.sort(
        (a, b) => b.nightDate.compareTo(a.nightDate) != 0
            ? b.nightDate.compareTo(a.nightDate)
            : b.recordedAt.compareTo(a.recordedAt),
      );
      final names = await app.db.query(
        'SELECT id,title FROM dream_series ORDER BY id DESC',
      );
      final ids = {for (final d in dreams) d.id: d};
      final map = <String, List<Dream>>{};
      for (final r in await app.db.query(
        "SELECT DISTINCT ds.dream_id,s.name FROM dream_symbols ds JOIN symbols s ON s.id=ds.symbol_id ORDER BY s.name",
      )) {
        final d = ids[r['dream_id']];
        if (d != null) (map[r['name'] as String] ??= []).add(d);
      }
      if (!mounted) return;
      setState(() {
        all = dreams;
        motifs = map;
        titles = {for (final r in names) r['id'] as int: r['title'] as String};
        if (!all.any((d) => d.nightDate.startsWith('$year-')))
          year = all.firstOrNull?.nightDate.substring(0, 4);
        loading = failed = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          loading = false;
          failed = true;
        });
    }
  }

  Future<void> open(Dream d) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DreamDetailPage(dreamId: d.id)),
    );
    if (mounted) await load();
  }

  Future<void> share() async {
    if (sharing ||
        !await confirmDialog(
          context,
          title: '分享年度统计图？',
          body: '只包含年份、场数、夜数、月份分布与情绪计数。请确认这些信息可以公开。',
          confirmLabel: '打开分享菜单',
        ) ||
        !mounted)
      return;
    setState(() => sharing = true);
    try {
      final layer =
          card.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await layer.toImage(pixelRatio: 2.5);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes!.buffer.asUint8List(),
              mimeType: 'image/png',
              name: 'dreams-$year.png',
            ),
          ],
          fileNameOverrides: ['dreams-$year.png'],
        ),
      );
    } catch (_) {
      if (mounted) Crumbs.show(context, '未能生成分享图，请稍后重试', error: true);
    } finally {
      if (mounted) setState(() => sharing = false);
    }
  }

  Future<void> edit({int? id, String? suggestion, List<Dream>? picks}) async {
    final available = all
        .where((d) => d.seriesId == null || d.seriesId == id)
        .toList();
    final chosen = available
        .where(
          (d) => id != null ? d.seriesId == id : picks?.contains(d) == true,
        )
        .map((d) => d.id)
        .toSet();
    var name = titles[id] ?? suggestion ?? '';
    final action = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, refresh) => AlertDialog(
          title: Text(id == null ? '新建连载' : '编辑连载'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: name,
                  maxLength: 28,
                  decoration: const InputDecoration(labelText: '连载名称'),
                  onChanged: (v) => refresh(() => name = v.trim()),
                ),
                Text(
                  '已选 ${chosen.length} 场 · 每场梦只加入一个连载',
                  style: DreamType.small,
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: available.length,
                    itemBuilder: (_, i) {
                      final d = available[i];
                      return CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          d.title ?? '未命名的梦',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(d.nightDate),
                        value: chosen.contains(d.id),
                        onChanged: (v) => refresh(() {
                          if (v == true) {
                            chosen.add(d.id);
                          } else {
                            chosen.remove(d.id);
                          }
                        }),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            if (id != null)
              TextButton(
                onPressed: () => Navigator.pop(c, 'remove'),
                child: const Text('解散'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: name.trim().isEmpty || chosen.isEmpty
                  ? null
                  : () => Navigator.pop(c, 'save'),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'remove' &&
        !await confirmDialog(
          context,
          title: '解散这个连载？',
          body: '保留全部原梦，只取消分组。',
          confirmLabel: '解散',
        ))
      return;
    if (!mounted) return;
    try {
      await app.db.transaction(() async {
        if (action == 'remove') {
          await app.db.run('DELETE FROM dream_series WHERE id=?', [id]);
          return;
        }
        final key = id ?? await app.misc.createSeries(name.trim());
        if (id != null) {
          await app.db.run('UPDATE dream_series SET title=? WHERE id=?', [
            name.trim(),
            id,
          ]);
          for (final d in available.where(
            (d) => d.seriesId == id && !chosen.contains(d.id),
          )) {
            await app.misc.unlinkSeries(d.id);
          }
        }
        for (final d in chosen) {
          await app.misc.linkSeries(d, key);
        }
      });
      if (mounted) await load();
    } catch (_) {
      if (mounted) Crumbs.show(context, '连载未保存，原梦保留，请重试', error: true);
    }
  }

  Widget tile(Dream d) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(d.title ?? '未命名的梦'),
    subtitle: Text(d.nightDate),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => open(d),
  );
  Widget group(int id) {
    final items = all.where((d) => d.seriesId == id).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(titles[id]!, style: DreamType.section)),
                IconButton(
                  onPressed: () => edit(id: id),
                  tooltip: '编辑连载',
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
            if (items.length >= 2) ...[
              Text(
                '上集回顾  ·  ${items[1].nightDate} 原梦摘录',
                style: DreamType.small,
              ),
              Text(
                items[1].text.isEmpty
                    ? (items[1].title ?? '暂无原文')
                    : items[1].text,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
            ] else
              const Text('再加入一场梦就能看到上集回顾。'),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('共 ${items.length} 集 · 最新在前'),
              children: items.map(tile).toList(),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final years = all.map((d) => d.nightDate.substring(0, 4)).toSet();
    final y = YearSummary(year ?? '', all);
    final peak = math.max(1, y.months.reduce(math.max));
    final moods = y.moods.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final ranked =
        motifs.entries
            .map(
              (e) => MapEntry(
                e.key,
                e.value
                    .where(
                      (d) => series
                          ? d.seriesId == null
                          : d.nightDate.startsWith('$year-'),
                    )
                    .toList(),
              ),
            )
            .where(
              (e) =>
                  e.value.isNotEmpty &&
                  (!series ||
                      e.value.map((d) => d.nightDate).toSet().length >= 2),
            )
            .toList()
          ..sort((a, b) => b.value.length.compareTo(a.value.length));
    return Scaffold(
      appBar: StudioBar(Relic.prism, title: const Text('梦的年轮')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : failed
          ? Center(
              child: TextButton(onPressed: load, child: const Text('读取失败，重试')),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('年度梦报')),
                    ButtonSegment(value: true, label: Text('梦境连载')),
                  ],
                  selected: {series},
                  onSelectionChanged: sharing
                      ? null
                      : (v) => setState(() => series = v.first),
                ),
                const SizedBox(height: 16),
                if (all.isEmpty && (!series || titles.isEmpty))
                  const DCard(child: Text('先在「记梦」归档一场梦，再来回看。示例梦不会计入。'))
                else if (series) ...[
                  FilledButton.icon(
                    onPressed: all.any((d) => d.seriesId == null)
                        ? () => edit()
                        : null,
                    icon: const Icon(Icons.add),
                    label: const Text('新建连载'),
                  ),
                  const SizedBox(height: 12),
                  if (ranked.isNotEmpty) ...[
                    const Text('跨夜重复的意象 · 点选预填，可修改', style: DreamType.small),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final m in ranked.take(6))
                          ActionChip(
                            label: Text('${m.key} · ${m.value.length}'),
                            onPressed: () =>
                                edit(suggestion: m.key, picks: m.value),
                          ),
                      ],
                    ),
                  ],
                  if (titles.isEmpty) const Text('把相关的梦放在一起。打开连载就能回看原梦。'),
                  for (final id in titles.keys) group(id),
                ] else ...[
                  if (years.length > 1)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final v in years)
                          ChoiceChip(
                            label: Text(v),
                            selected: v == year,
                            onSelected: sharing
                                ? null
                                : (_) => setState(() => year = v),
                          ),
                      ],
                    ),
                  RepaintBoundary(
                    key: card,
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xffffe6c7),
                            Color(0xfffff8e9),
                            Color(0xffe1eddf),
                          ],
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$year   /   ${app.isDemo ? "虚构演示" : "年度梦报"}',
                            style: DreamType.small,
                          ),
                          const SizedBox(height: 18),
                          Text(
                            '在 ${y.nights.length} 个夜晚，\n留住了 ${y.count} 场梦。',
                            style: DreamType.pageTitle.copyWith(
                              color: DreamColors.gold,
                              height: 1.55,
                            ),
                          ),
                          const SizedBox(height: 24),
                          const Text('每月归档场数', style: DreamType.small),
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (int i = 0; i < 12; i++)
                                Expanded(
                                  child: Column(
                                    children: [
                                      if (y.months[i] > 0)
                                        FittedBox(
                                          child: Text(
                                            '${y.months[i]}',
                                            style: DreamType.small,
                                          ),
                                        ),
                                      Container(
                                        width: 8,
                                        height: 3 + 64 * y.months[i] / peak,
                                        margin: const EdgeInsets.symmetric(
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: y.months[i] == peak
                                              ? DreamColors.gold
                                              : y.months[i] > 0
                                              ? DreamColors.moon
                                              : DreamColors.raised,
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                      ),
                                      FittedBox(
                                        child: Text(
                                          '${i + 1}',
                                          style: DreamType.small,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 22),
                          if (moods.isNotEmpty)
                            Text(
                              moods
                                  .take(4)
                                  .map((e) => '${e.key} ${e.value} 场')
                                  .join('   ·   '),
                            ),
                          const SizedBox(height: 20),
                          const Text('☾   梦境档案员', style: DreamType.small),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: sharing ? null : share,
                    icon: const Icon(Icons.ios_share),
                    label: const Text('分享上方统计图'),
                  ),
                  const SizedBox(height: 12),
                  if (ranked.isNotEmpty)
                    const Text('常见意象 · 仅自己可见', style: DreamType.section),
                  for (final m in ranked.take(6))
                    ExpansionTile(
                      title: Text('${m.key}   ${m.value.length} 场'),
                      children: m.value.map(tile).toList(),
                    ),
                ],
              ],
            ),
    );
  }
}
