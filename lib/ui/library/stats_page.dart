import '../sculpture.dart';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/notices.dart';
import '../../core/theme.dart';
import '../../services/app_scope.dart';
import '../common.dart';
import '../read/read_page.dart';
import '../widgets.dart';

/// S17 统计：情绪、意象频次，同时显示样本量（F2.6）。
class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  late final AppScope slf = AppScope.of(context);
  DreamStatSnapshot? _stats;
  List<SymbolStat> _symbols = const [];
  List<PreSleepLog> _preSleep = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final stats = await slf.symbols.stats();
    final symbols = await slf.symbols.list();
    final preSleep = await slf.misc.recentPreSleep(limit: 14);
    if (!mounted) return;
    setState(() {
      _stats = stats;
      _symbols = symbols;
      _preSleep = preSleep;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _stats;
    return DPage(
      relic: Relic.books,
      title: '统计',
      subtitle: s == null
          ? null
          : '样本 ${s.dreamCount} 场'
                '${s.fromDate == null ? '' : ' · ${s.fromDate} 至 ${s.toDate}'}',
      child: _loading || s == null
          ? const LoadingBox(height: 240)
          : RefreshIndicator(
              onRefresh: _load,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (s.dreamCount == 0)
                    NoticeView(notice: DreamNotice.e14(0))
                  else ...[
                    _totals(s),
                    const SizedBox(height: 20),
                    SectionTitle(
                      '记录时的情绪',
                      trailing: Text(
                        '已记录 ${s.moodCounts.values.fold<int>(0, (a, b) => a + b)} 场',
                        style: DreamType.small,
                      ),
                    ),
                    _moodCard(s),
                    const SizedBox(height: 20),
                    SectionTitle(
                      '意象频次',
                      trailing: Text(
                        '共 ${_symbols.length} 个词条',
                        style: DreamType.small,
                      ),
                    ),
                    _symbolCard(),
                    const SizedBox(height: 20),
                    SectionTitle(
                      '已记录的睡前上下文',
                      trailing: Text(
                        '${_preSleep.length} 天',
                        style: DreamType.small,
                      ),
                    ),
                    _preSleepCard(),
                    const SizedBox(height: 16),
                    const InlineHint('统计只来自已确认入库的梦；示例梦与未确认草稿不计入。'),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _totals(DreamStatSnapshot s) {
    return DCard(
      child: Wrap(
        spacing: 32,
        runSpacing: 16,
        children: [
          StatTile(value: '${s.dreamCount}', label: '已入库的梦'),
          StatTile(
            value: '${s.lucidCount}',
            label: '清醒梦',
            color: DreamColors.moon,
          ),
          StatTile(
            value: '${s.nightmareCount}',
            label: '噩梦',
            color: DreamColors.error,
          ),
          StatTile(
            value: '${_symbols.length}',
            label: '个人意象词条',
            color: DreamColors.dream,
          ),
        ],
      ),
    );
  }

  Widget _moodCard(DreamStatSnapshot s) {
    if (s.moodCounts.isEmpty) {
      return const DCard(child: Text('还没有记录情绪', style: DreamType.small));
    }
    final sorted = _sorted(s.moodCounts);
    return DCard(
      child: Column(
        children: [
          for (final e in sorted)
            BarRow(
              label: Mood.fromCode(e.key)?.label ?? e.key,
              value: e.value,
              max: sorted.first.value,
            ),
        ],
      ),
    );
  }

  Widget _symbolCard() {
    if (_symbols.isEmpty) {
      return const DCard(child: Text('入库的梦还没有标注意象', style: DreamType.small));
    }
    return DCard(
      child: Column(
        children: [
          for (final e in _symbols.take(10))
            BarRow(
              label: e.name,
              value: e.dreamCount,
              max: _symbols.first.dreamCount,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SymbolEntryPage(symbolId: e.symbolId),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _preSleepCard() {
    if (_preSleep.isEmpty) {
      return const DCard(child: Text('还没有睡前打点', style: DreamType.small));
    }
    return DCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final p in _preSleep.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 84,
                    child: Text(p.logDate, style: DreamType.small),
                  ),
                  Expanded(
                    child: Text(
                      _preSleepLine(p),
                      style: DreamType.body.copyWith(fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          const InlineHint('只显示你自己填过的项；缺填表示“未记录”，不计入推断。'),
        ],
      ),
    );
  }

  static List<MapEntry<String, int>> _sorted(Map<String, int> m) {
    final list = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return list;
  }

  static String _preSleepLine(PreSleepLog p) {
    final parts = <String>[];
    if ((p.dayResidue ?? '').isNotEmpty) parts.add('白天残留：${p.dayResidue}');
    if (p.stress != null) parts.add('压力 ${p.stress}/5');
    if ((p.caffeine ?? '').isNotEmpty) parts.add('咖啡 ${p.caffeine}');
    if ((p.exercise ?? '').isNotEmpty) parts.add('运动 ${p.exercise}');
    if (p.morningSleepQuality != null) {
      parts.add('睡后 ${p.morningSleepQuality}/5');
    }
    return parts.isEmpty ? '未记录' : parts.join('；');
  }
}

/// 统计摘要小卡（其他页面可复用，始终与样本量一同展示）。
class StatsSummaryCard extends StatelessWidget {
  const StatsSummaryCard({
    super.key,
    required this.stats,
    required this.symbols,
  });
  final DreamStatSnapshot stats;
  final List<SymbolStat> symbols;

  @override
  Widget build(BuildContext context) {
    return DCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('样本 ${stats.dreamCount} 场', style: DreamType.body),
          const SizedBox(height: 8),
          if (symbols.isEmpty)
            const Text('还没有个人意象记录', style: DreamType.small)
          else
            for (final e in symbols.take(5))
              BarRow(
                label: e.name,
                value: e.dreamCount,
                max: symbols.first.dreamCount,
              ),
        ],
      ),
    );
  }
}
