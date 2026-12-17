import 'personal_reading_page.dart';

import 'dart:math' as math;

import 'world.dart';

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../core/time.dart';
import '../../data/dream_profile.dart';
import '../../services/app_scope.dart';
import '../library/dream_detail.dart';
import '../record/pre_sleep_page.dart';
import '../sculpture.dart';
import '../widgets.dart';
import 'profile_stars.dart';

class ProfileEntry extends StatelessWidget {
  const ProfileEntry({super.key});
  @override
  Widget build(BuildContext context) {
    final demo = AppScope.of(context).isDemo;
    return DCard(
      color: const Color(0xff222e50),
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ProfilePage()),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.blur_circular_rounded,
            size: 36,
            color: DreamColors.moon,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('梦境画像', style: DreamType.section),
                const SizedBox(height: 3),
                Text(
                  demo ? '看看林屿反复梦见了什么' : '意象、情绪与白天经历',
                  style: DreamType.small,
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: DreamColors.dream),
        ],
      ),
    );
  }
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late final scope = AppScope.of(context);
  int days = 30;
  late Future<DreamProfile> data;
  final scroll = ScrollController();
  Future<DreamProfile> _read() =>
      DreamProfile.load(scope.db, days: days == 0 ? null : days);
  @override
  void initState() {
    super.initState();
    data = _read();
    scope.queueVersion.addListener(_refresh);
  }

  @override
  void dispose() {
    scope.queueVersion.removeListener(_refresh);
    scroll.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        data = _read();
      });
    }
  }

  Future<void> _sources(
    String title,
    List<ProfileDream> items, {
    bool log = false,
  }) async {
    final picked = await showModalBottomSheet<ProfileDream>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * .70,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: DreamType.section,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text('${items.length} 场梦', style: DreamType.small),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close),
                      tooltip: '关闭',
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final d = items[i];
                    final quote = d.symbols[title];
                    return DCard(
                      onTap: () => Navigator.pop(ctx, d),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${d.night}   ·   ${d.mood?.label ?? '未标情绪'}',
                            style: DreamType.small.copyWith(
                              color: moodColor(d.mood),
                            ),
                          ),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Expanded(
                                child: Text(d.name, style: DreamType.body),
                              ),
                              const Icon(Icons.chevron_right, size: 18),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            quote != null && quote.isNotEmpty
                                ? '「$quote」'
                                : d.snippet,
                            style: DreamType.small,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (d.literal && quote != null)
                            const Text('来自原文字面匹配', style: DreamType.small),
                          if (log && d.highlight.isNotEmpty) ...[
                            const Divider(height: 22),
                            Text(
                              '白天  ·  ${d.highlight}',
                              style: DreamType.small.copyWith(
                                color: DreamColors.gold,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DreamDetailPage(dreamId: picked.id)),
    );
    _refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: StudioBar(
      Relic.orbit,
      title: const Text('梦境画像'),
      actions: [
        IconButton(
          tooltip: '画像说明',
          onPressed: _about,
          icon: const Icon(Icons.info_outline_rounded),
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Row(
              children: [
                for (final n in [7, 30, 90, 0])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 44),
                          backgroundColor: days == n
                              ? DreamColors.dream
                              : DreamColors.card,
                          foregroundColor: days == n
                              ? DreamColors.night
                              : DreamColors.textDim,
                        ),
                        onPressed: () {
                          if (scroll.hasClients) scroll.jumpTo(0);
                          setState(() {
                            days = n;
                            data = _read();
                          });
                        },
                        child: Text(n == 0 ? '全部' : '$n 夜'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<DreamProfile>(
              future: data,
              builder: (ctx, snap) {
                if (snap.connectionState != ConnectionState.done)
                  return const Center(child: CircularProgressIndicator());
                if (snap.hasError)
                  return Center(
                    child: TextButton(
                      onPressed: _refresh,
                      child: const Text('读取失败，点此重试'),
                    ),
                  );
                return _body(snap.requireData);
              },
            ),
          ),
        ],
      ),
    ),
  );

  void _about() => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('画像如何生成'),
      content: const SingleChildScrollView(
        child: Text(
          '只使用当前档案中已经保存的原梦和对应的睡前打点。草稿、普通示例、解读和续写不计入。按本地夜晚统计，凌晨 5 点前仍算前一夜。\n\n优先使用你确认的意象。缺少标签时查找原文中的常用词，字面匹配可能有误，可以编辑原梦修正。画像名称取自跨夜复现的意象或常见情绪。\n\n星点对应最近至多 90 场梦，颜色代表情绪，尺寸反映强度。图中央意象随常见情绪变化。\n\n只在本机重新计算，不发送原文。数据反映记录习惯，不判断人格、心理健康或未来。',
          style: DreamType.body,
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('知道了')),
      ],
    ),
  );
  Widget _body(DreamProfile profile) {
    final p = profile.current;
    if (p.count == 0) {
      return ListView(
        controller: scroll,
        padding: const EdgeInsets.all(24),
        children: [
          const Center(child: Sculpture(Relic.lamp, size: 135)),
          Text(
            days == 0 ? '还没有归档的个人梦' : '近 $days 夜没有归档的梦',
            textAlign: TextAlign.center,
            style: DreamType.section,
          ),
          const SizedBox(height: 12),
          const Text(
            '保存第一场梦后就能看到星点。普通示例和草稿不会进入画像。',
            style: DreamType.small,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          if (days != 0)
            FilledButton(
              onPressed: () => setState(() {
                days = 0;
                data = _read();
              }),
              child: const Text('查看全部夜晚'),
            )
          else
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('返回'),
            ),
        ],
      );
    }
    final prev = profile.previous;
    final changes = prev != null && prev.enough && p.enough;
    final recent = p.top;
    final previousHits = prev == null || recent == null
        ? <ProfileDream>[]
        : prev.dreams.where((d) => d.symbols.containsKey(recent.name)).toList();
    final withDay = p.dreams.where((d) => d.highlight.isNotEmpty).toList();
    final topPairs = p.duets.take(3);
    return RefreshIndicator(
      onRefresh: () async {
        _refresh();
        await data;
      },
      child: ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          Text(
            '${profile.start ?? p.dreams.last.night}    —    ${profile.end}',
            style: DreamType.small,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(17, 12, 10, 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0x409DB4F9)),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xff34365e),
                  Color(0xff192b49),
                  Color(0xff152139),
                ],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            scope.isDemo ? '林屿的梦境星图' : '我的梦境星图',
                            style: DreamType.small.copyWith(
                              color: DreamColors.gold,
                              letterSpacing: 1.3,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            p.title,
                            style: DreamType.pageTitle.copyWith(
                              fontSize: 23,
                              letterSpacing: 1,
                            ),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '${p.nights} 夜  ·  ${p.count} 场梦',
                            style: DreamType.body.copyWith(fontSize: 14),
                          ),
                        ],
                      ),
                    ),
                    SizedBox.square(
                      dimension: math.min(
                        148.0,
                        MediaQuery.sizeOf(context).width * .36,
                      ),
                      child: ProfileStars(p),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    p.note,
                    style: DreamType.body.copyWith(fontSize: 15, height: 1.65),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    if (recent != null && p.enough)
                      TextButton(
                        onPressed: () => _sources(recent.name, recent.dreams),
                        child: const Text('查看依据'),
                      ),
                    TextButton(
                      onPressed: () => _sources('画像原梦', p.dreams),
                      child: const Text('全部原梦'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      WorldPage(period: p, days: days, openSources: _sources),
                ),
              );
              _refresh();
            },
            icon: const Icon(Icons.public_rounded),
            label: const Text('进入我的梦境世界'),
          ),
          const SizedBox(height: 10),
          const ReadingEntry(),
          if (p.enough &&
              recent != null &&
              p.topFeeling.length >= 2 &&
              p.topFeeling[1].dreams.length >= 2) ...[
            _heading('同一个意象，两种感受', '回看原梦'),
            DCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '同样梦见「${recent.name}」，感到${p.topFeeling.first.name}和${p.topFeeling[1].name}时，场景或身边的人有何不同？',
                    style: DreamType.body,
                  ),
                  const SizedBox(height: 10),
                  for (final feeling in p.topFeeling.take(2)) ...[
                    InkWell(
                      onTap: () => _sources(
                        '「${recent.name}」 · ${feeling.name}',
                        feeling.dreams,
                        log: true,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            DPill(
                              feeling.name,
                              color: moodColor(feeling.dreams.first.mood),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                feeling.dreams.first.name,
                                style: DreamType.small,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              '${feeling.dreams.length} 场',
                              style: DreamType.small,
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: DreamColors.textDim,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (p.moods.isNotEmpty) ...[
            _heading('情绪底色', '${p.feelingCount} 场有标注'),
            _bars(p.moods, p.feelingCount, emotion: true),
          ],
          _heading('常见意象', '${p.tagged} 场有意象'),
          if (p.themes.isEmpty)
            const DCard(
              child: Text('在原梦中补充一两个意象，下次就可以从这里找回来。', style: DreamType.small),
            )
          else
            _bars(p.themes, p.count),
          if (p.dreams.any((d) => d.literal))
            const Padding(
              padding: EdgeInsets.only(top: 7),
              child: Text('部分未标注的梦使用了原文字面匹配，可打开原梦校对。', style: DreamType.small),
            ),
          if (prev != null) ...[
            _heading('两个时段的变化', '每段 $days 夜'),
            DCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _periodLine('这段时间', p),
                  _periodLine('前一段时间', prev),
                  if (!changes)
                    const Text(
                      '样本不足。两个时段都至少有 5 场梦、3 个夜晚后再比较。',
                      style: DreamType.small,
                    )
                  else if (recent != null) ...[
                    const Divider(height: 20),
                    Text(
                      '「${recent.name}」在前一段有 ${previousHits.length}/${prev.count} 场提到，这一段有 ${recent.dreams.length}/${p.count} 场。',
                      style: DreamType.body,
                    ),
                    Wrap(
                      children: [
                        if (previousHits.isNotEmpty)
                          TextButton(
                            onPressed: () =>
                                _sources(recent.name, previousHits),
                            child: const Text('查看前一段'),
                          ),
                        TextButton(
                          onPressed: () => _sources(recent.name, recent.dreams),
                          child: const Text('查看这一段'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (p.enough && topPairs.isNotEmpty) ...[
            _heading('一起出现的意象', '至少跨 2 夜'),
            DCard(
              child: Column(
                children: [for (final e in topPairs) _row(e.name, e.dreams)],
              ),
            ),
          ],
          if (p.cast.isNotEmpty) ...[
            _heading('梦中人物', '按出场梦数'),
            DCard(
              child: Column(
                children: [
                  for (final e in p.cast.take(5)) _row(e.name, e.dreams),
                ],
              ),
            ),
          ],
          if (p.flags.any((g) => g.dreams.isNotEmpty)) ...[
            _heading('梦中的状态', '可同时出现'),
            DCard(
              child: Column(
                children: [
                  for (final e in p.flags)
                    if (e.dreams.isNotEmpty) _row(e.name, e.dreams),
                ],
              ),
            ),
          ],
          _heading('白天与梦', '${ProfilePeriod.nightsOf(withDay)} 夜有经历'),
          _dayCard(p, withDay),
          const SizedBox(height: 18),
          const Text(
            '仅在本机按已归档的梦重新计算。这里描述的是梦里出现的内容，不用于诊断或预测。',
            style: DreamType.small,
          ),
        ],
      ),
    );
  }

  Widget _periodLine(String label, ProfilePeriod p) => InkWell(
    onTap: p.count == 0 ? null : () => _sources(label, p.dreams),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(child: Text(label, style: DreamType.body)),
          Text('${p.nights} 夜 · ${p.count} 场', style: DreamType.small),
          const Icon(Icons.chevron_right, size: 18),
        ],
      ),
    ),
  );
  Widget _heading(String title, String hint) => Padding(
    padding: const EdgeInsets.only(top: 15),
    child: SectionTitle(title, trailing: Text(hint, style: DreamType.small)),
  );
  Widget _row(String label, List<ProfileDream> entries, {bool day = false}) =>
      InkWell(
        onTap: () => _sources(label, entries, log: day),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: DreamType.body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '${entries.length} 场',
                style: DreamType.small.copyWith(color: DreamColors.moon),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: DreamColors.textDim,
              ),
            ],
          ),
        ),
      );
  Widget _bars(List<ProfileGroup> groups, int total, {bool emotion = false}) {
    final show = groups.take(emotion ? 9 : 6);
    return DCard(
      child: Column(
        children: [
          for (final e in show)
            InkWell(
              onTap: () => _sources(e.name, e.dreams),
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    SizedBox(
                      width: 68,
                      child: Text(
                        e.name,
                        style: DreamType.body,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          minHeight: 7,
                          value: e.dreams.length / total,
                          color: emotion
                              ? moodColor(e.dreams.first.mood)
                              : DreamColors.dream,
                          backgroundColor: DreamColors.raised,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 86,
                      child: Text(
                        '${e.dreams.length} 场 · ${(e.dreams.length * 100 / total).round()}%',
                        textAlign: TextAlign.end,
                        style: DreamType.small,
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right,
                      size: 16,
                      color: DreamColors.textDim,
                    ),
                  ],
                ),
              ),
            ),
          if (!emotion)
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('占这一时段全部原梦的比例。同一场可有多个意象。', style: DreamType.small),
            ),
        ],
      ),
    );
  }

  Widget _dayCard(ProfilePeriod p, List<ProfileDream> matched) {
    final high = p.pressure(true), low = p.pressure(false);
    return DCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (matched.isNotEmpty) ...[
            _row('对照当天经历', matched, day: true),
            Text(
              matched.first.highlight,
              style: DreamType.body,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            Text('同夜的梦  ·  ${matched.first.name}', style: DreamType.small),
            const Divider(height: 28),
          ],
          if (ProfilePeriod.nightsOf(high) >= 3 &&
              ProfilePeriod.nightsOf(low) >= 3) ...[
            const Text('标为「紧张」的夜晚', style: DreamType.body),
            for (final list in [high, low])
              InkWell(
                onTap: () => _sources(
                  list == high ? '压力 4–5 分' : '压力 1–2 分',
                  list,
                  log: true,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          list == high ? '压力 4–5 分' : '压力 1–2 分',
                          style: DreamType.small,
                        ),
                      ),
                      Text(
                        '${ProfilePeriod.tenseNights(list)} / ${ProfilePeriod.nightsOf(list)} 夜',
                        style: DreamType.body,
                      ),
                      const Icon(Icons.chevron_right, size: 18),
                    ],
                  ),
                ),
              ),
            const Text(
              '只算同时填写压力和梦中情绪的夜晚。同夜多场只算一次。两者同时出现不能说明因果。',
              style: DreamType.small,
            ),
          ] else
            const Text(
              '对照样本不足。压力 1–2 分和 4–5 分的夜晚各至少 3 夜，并填写梦中情绪后，才能对照。',
              style: DreamType.small,
            ),
          TextButton(
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      PreSleepPage(initialDate: p.dreams.first.night),
                ),
              );
              _refresh();
            },
            child: Text(
              '查看 ${DreamTime.dateFromKey(p.dreams.first.night)} 的睡前打点',
            ),
          ),
        ],
      ),
    );
  }
}
