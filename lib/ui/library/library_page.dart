import '../sculpture.dart';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/notices.dart';
import '../../core/theme.dart';
import '../../core/time.dart';
import '../../services/app_scope.dart';
import '../common.dart';
import '../record/draft_flow.dart';
import '../record/record_page.dart';
import '../widgets.dart';
import 'dream_detail.dart';
import 'search_page.dart';
import 'stats_page.dart';
import 'graph_page.dart';
import 'people_page.dart';

/// S11 梦境列表：时间线、日历、日期及情绪筛选。空库可录梦。
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  late final AppScope slf = AppScope.of(context);

  List<Dream> _items = const [];
  bool _loading = true;
  Mood? _mood;
  DateTime? _dateFilter;
  bool _calendar = false;

  @override
  void initState() {
    super.initState();
    _calendar = slf.state.libraryCalendar;
    _load();
    slf.queueVersion.addListener(_load);
  }

  @override
  void dispose() {
    slf.queueVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final all = await slf.dreams.list(includeSample: slf.state.sampleMode);
    if (!mounted) return;
    setState(() {
      _items = all.where((d) {
        if (_mood != null && d.mood != _mood!.code) return false;
        if (_dateFilter != null &&
            d.nightDate != DreamTime.dateKey(_dateFilter!)) {
          return false;
        }
        return true;
      }).toList();
      _loading = false;
    });
  }

  void _setCalendar(bool v) {
    setState(() => _calendar = v);
    slf.state.setLibraryCalendar(v);
  }

  Future<void> _open(Dream d) async {
    if (d.status != DreamStatus.ready) {
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => ReviewPage(dreamId: d.id)));
    } else {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => DreamDetailPage(dreamId: d.id)));
    }
    _load();
  }

  void _push(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final hasFilter = _mood != null || _dateFilter != null;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _header(hasFilter)),
            if (_loading)
              const SliverToBoxAdapter(child: LoadingBox())
            else if (_items.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _empty(),
                ),
              )
            else if (_calendar)
              SliverToBoxAdapter(child: _calendarView())
            else
              _timelineView(),
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
          ],
        ),
      ),
    );
  }

  bool _filters = false;
  Widget _header(bool hasFilter) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const GalleryTitle('梦库', '沿着时间，找回细节', Relic.books),
          Row(
            children: [
              Expanded(
                child: Material(
                  color: DreamColors.card,
                  shape: const StadiumBorder(
                    side: BorderSide(color: DreamColors.hairline),
                  ),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => _push(const SearchPage()),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.search_rounded,
                            size: 21,
                            color: DreamColors.moon,
                          ),
                          SizedBox(width: 9),
                          Expanded(
                            child: Text('搜索梦境、意象', style: DreamType.small),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              PopupMenuButton<int>(
                tooltip: '梦库工具',
                icon: const Icon(Icons.more_horiz_rounded),
                onSelected: (v) {
                  _push(
                    [
                      const StatsPage(),
                      const GraphPage(),
                      const PeoplePage(),
                    ][v],
                  );
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 0, child: Text('统计')),
                  PopupMenuItem(value: 1, child: Text('意象图谱')),
                  PopupMenuItem(value: 2, child: Text('人物表')),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final pair in [(false, '时间线'), (true, '日历')])
                TextButton(
                  onPressed: () => _setCalendar(pair.$1),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(54, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        pair.$2,
                        style: DreamType.body.copyWith(
                          fontWeight: _calendar == pair.$1
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: _calendar == pair.$1
                              ? DreamColors.text
                              : DreamColors.textDim,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Container(
                        height: 3,
                        width: 18,
                        decoration: BoxDecoration(
                          color: _calendar == pair.$1
                              ? DreamColors.dream
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ],
                  ),
                ),
              const Spacer(),
              if (slf.state.sampleMode) const DPill('示例', dense: true),
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                ),
                onPressed: () => setState(() => _filters = !_filters),
                icon: Icon(
                  Icons.tune_rounded,
                  size: 17,
                  color: hasFilter ? DreamColors.dream : DreamColors.textDim,
                ),
                label: Text(
                  _filters
                      ? '收起'
                      : hasFilter
                      ? '已筛选'
                      : '筛选',
                  style: DreamType.small,
                ),
              ),
            ],
          ),
          if (_filters)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.calendar_today_outlined, size: 16),
                    label: Text(
                      _dateFilter == null
                          ? '全部日期'
                          : DreamTime.dateKey(_dateFilter!),
                    ),
                    onPressed: _pickDate,
                  ),
                  for (final m in Mood.values)
                    ChoiceChip(
                      label: Text(m.label),
                      selected: _mood == m,
                      onSelected: (on) {
                        setState(() => _mood = on ? m : null);
                        _load();
                      },
                    ),
                ],
              ),
            ),
          if (hasFilter)
            Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                label: Text(
                  [
                    if (_dateFilter != null) DreamTime.dateKey(_dateFilter!),
                    if (_mood != null) _mood!.label,
                  ].join('  ·  '),
                ),
                deleteButtonTooltipMessage: '清除筛选',
                onDeleted: () {
                  setState(() {
                    _dateFilter = null;
                    _mood = null;
                  });
                  _load();
                },
              ),
            ),
          if (slf.state.sampleMode) const InlineHint('示例梦不计入个人统计、解读和周报。'),
        ],
      ),
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dateFilter ?? now,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
      helpText: '选择夜晚日期',
    );
    if (picked == null) return;
    setState(() => _dateFilter = picked);
    _load();
  }

  bool _capturing = false;
  Future<void> _capture(bool voice) async {
    if (_capturing) return;
    _capturing = true;
    try {
      final int? id;
      var manual = !voice;
      if (voice) {
        final result = await Navigator.push<RecordingResult>(
          context,
          MaterialPageRoute(builder: (_) => const RecordingPage()),
        );
        id = result?.dreamId;
        manual = result?.manual ?? false;
      } else {
        id = await slf.dreams.createDraft(
          status: DreamStatus.review,
          wakeMode: 'text',
          transcriptClean: '',
        );
      }
      if (id == null || !mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ReviewPage(dreamId: id!, manualEntry: manual),
        ),
      );
      if (mounted) slf.queueVersion.value++;
    } finally {
      _capturing = false;
    }
  }

  Widget _empty() {
    return EmptyBlock(
      notice: hasAnyFilter ? DreamNotice.e12 : DreamNotice.e13,
      onPrimary: hasAnyFilter
          ? () {
              setState(() {
                _mood = null;
                _dateFilter = null;
              });
              _load();
            }
          : () => _capture(true),
      onSecondary: hasAnyFilter ? null : () => _capture(false),
      // 个人库为空时，提供一个查看示例梦的入口，避免“点了载入示例却看不到任何梦”。
      extra: FutureBuilder<int>(
        future: slf.samples.count(),
        builder: (context, snap) {
          final n = snap.data ?? 0;
          if (n <= 0) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: DreamSpace.gap),
            child: TextButton.icon(
              onPressed: () {
                slf.state.setSampleMode(!slf.state.sampleMode);
                _load();
              },
              icon: const Icon(Icons.badge_outlined, size: 18),
              label: Text(slf.state.sampleMode ? '隐藏示例梦（$n 条）' : '查看示例梦（$n 条）'),
            ),
          );
        },
      ),
    );
  }

  bool get hasAnyFilter => _mood != null || _dateFilter != null;

  Widget _timelineView() {
    final groups = <String, List<Dream>>{};
    for (final d in _items) {
      groups.putIfAbsent(d.nightDate, () => []).add(d);
    }
    final keys = groups.keys.toList()..sort((a, b) => b.compareTo(a));
    return SliverList(
      delegate: SliverChildBuilderDelegate((context, index) {
        if (index == keys.length) return const SizedBox(height: 40);
        final key = keys[index];
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    DreamTime.dateFromKey(key),
                    style: DreamType.label.copyWith(color: DreamColors.moon),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    DreamTime.weekday(DateTime.parse(key)),
                    style: DreamType.small,
                  ),
                  const SizedBox(width: 8),
                  Text('${groups[key]!.length} 场', style: DreamType.small),
                ],
              ),
              const SizedBox(height: 8),
              for (final d in groups[key]!) ...[
                DreamRow(dream: d, onTap: () => _open(d)),
                const SizedBox(height: 8),
              ],
            ],
          ),
        );
      }, childCount: keys.length + 1),
    );
  }

  Widget _calendarView() {
    final byDate = {for (final d in _items) d.nightDate: d};
    if (byDate.isEmpty) return _empty();
    final keys = byDate.keys.toList()..sort((a, b) => b.compareTo(a));
    final first = DateTime.parse(keys.first);
    final year = first.year;
    final month = first.month;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final leading = DateTime(year, month, 1).weekday % 7;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$year 年 $month 月', style: DreamType.section),
          const SizedBox(height: 8),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 7,
            childAspectRatio: 1,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            children: [
              for (final w in const ['日', '一', '二', '三', '四', '五', '六'])
                Center(child: Text(w, style: DreamType.small)),
              for (var i = 0; i < leading; i++) const SizedBox.shrink(),
              for (var day = 1; day <= daysInMonth; day++)
                _dayCell(
                  year,
                  month,
                  day,
                  byDate['$year-${_two(month)}-${_two(day)}'],
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('最近的梦', style: DreamType.section),
          const SizedBox(height: 8),
          for (final key in keys.take(5)) ...[
            DreamRow(dream: byDate[key]!, onTap: () => _open(byDate[key]!)),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _dayCell(int year, int month, int day, Dream? dream) {
    final selected = dream != null;
    return Semantics(
      button: selected,
      label: selected ? '$day 日，有 ${dream.title ?? '一场梦'}' : '$day 日',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: selected ? () => _open(dream) : null,
        child: Container(
          decoration: BoxDecoration(
            color: selected
                ? DreamColors.dream.withValues(alpha: 0.24)
                : DreamColors.card,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('$day', style: DreamType.body.copyWith(fontSize: 14)),
              if (selected)
                Container(
                  margin: const EdgeInsets.only(top: 2),
                  width: 5,
                  height: 5,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: DreamColors.moon,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _two(int v) => v.toString().padLeft(2, '0');
}

/// 列表行：标题、摘要、情绪、状态、编辑标记。
class DreamRow extends StatelessWidget {
  const DreamRow({super.key, required this.dream, required this.onTap});
  final Dream dream;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = dream;
    final title = (d.title?.trim().isNotEmpty ?? false)
        ? d.title!
        : (d.text.isEmpty
              ? '（还没有文字）'
              : d.text.substring(0, d.text.length.clamp(0, 12)));
    return DCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              if (d.isSample) ...[
                const DPill('示例', color: DreamColors.moon, dense: true),
                const SizedBox(width: 6),
              ],
              MoodPill(d.moodEnum, intensity: d.moodIntensity),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            d.text.isEmpty ? '本机已保存录音，等待转写' : d.text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: DreamType.small,
          ),
          if (d.status != DreamStatus.ready || d.audioPath != null) ...[
            const SizedBox(height: 9),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (d.status != DreamStatus.ready) DraftStatusChip(dream: d),
                if (d.audioPath != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.graphic_eq_rounded,
                        size: 16,
                        color: DreamColors.moon,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        DreamTime.mmssFromMs(d.audioDurationMs),
                        style: DreamType.small,
                      ),
                    ],
                  ),
                Text(
                  DreamTime.friendly(DreamTime.parseOrNow(d.recordedAt)),
                  style: DreamType.small,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 未入库状态显示原因（暂停原因来自 job_json）。
class DraftStatusChip extends StatelessWidget {
  const DraftStatusChip({super.key, required this.dream});
  final Dream dream;

  @override
  Widget build(BuildContext context) {
    final job = DreamJob.tryParse(dream.jobJson);
    final paused = job?.pausedReason;
    final reason = switch (paused) {
      'unauthorized' => '等待授权',
      'key_invalid' => '密钥无效',
      'quota' => '额度不足',
      'offline' || 'error' => '可在联网后重试',
      _ => null,
    };
    return StatusChip(dream.status, reason: reason);
  }
}
