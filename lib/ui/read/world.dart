import 'compare_dreams.dart';

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/dream_profile.dart';
import '../../data/day_links.dart';
import '../../services/app_scope.dart';
import '../sculpture.dart';
import '../widgets.dart';
import 'orbit_map.dart';
import 'profile_stars.dart';
import 'knowledge_page.dart';
import 'atlas.dart';

class WorldPage extends StatefulWidget {
  const WorldPage({
    super.key,
    required this.period,
    required this.openSources,
    required this.days,
  });
  final ProfilePeriod period;
  final int days;
  final Future<void> Function(String, List<ProfileDream>, {bool log})
  openSources;
  @override
  State<WorldPage> createState() => _WorldState();
}

class _WorldState extends State<WorldPage> {
  late ProfilePeriod p = widget.period;
  String? choice;
  Factor factor = Factor.coffee;
  late final scope = AppScope.of(context);
  late final updated = scope.queueVersion;
  @override
  void initState() {
    super.initState();
    updated.addListener(refresh);
  }

  @override
  void dispose() {
    updated.removeListener(refresh);
    super.dispose();
  }

  Future<void> refresh() async {
    if (!mounted) return;
    final latest = await DreamProfile.load(
      scope.db,
      days: widget.days == 0 ? null : widget.days,
    );
    if (mounted) setState(() => p = latest.current);
  }

  Future<void> sources(String s, List<ProfileDream> list) async {
    await widget.openSources(s, list, log: true);
    await refresh();
  }

  Relic form(String t) {
    if (RegExp('海|水|船|雨|河|湖').hasMatch(t)) return Relic.sail;
    if (RegExp('学校|书|纸|考|信|教室').hasMatch(t)) return Relic.books;
    if (RegExp('灯|月|星|天|家|火').hasMatch(t)) return Relic.lamp;
    if (RegExp('花|树|林|鸟|蝴蝶|猫').hasMatch(t)) return Relic.prism;
    return Relic.orbit;
  }

  Future<void> explore(String topic) async {
    await KnowledgeBootstrap.forScope(scope).ensureLoaded();
    final result = await scope.kb.search(topic, limit: 4);
    if (!mounted) return;
    final id = result.firstOrNull?.card.conceptId;
    if (id == null) {
      Crumbs.show(context, '暂时没有对应词条，可在知识图谱中搜索相近意象。');
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => Atlas(initial: id)),
    );
  }

  Widget bar(String label, DayGroup g, Color tint) => InkWell(
    onTap: g.n == 0 ? null : () => sources(label, g.items),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: DreamType.body)),
              Text('${g.k} / ${g.n} 夜', style: DreamType.small),
              const Icon(Icons.chevron_right, size: 18),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: g.rate,
            color: tint,
            minHeight: 7,
            borderRadius: BorderRadius.circular(8),
            backgroundColor: const Color(0x382783ac),
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final groups = p.themes;
    if (groups.isEmpty)
      return Scaffold(
        appBar: StudioBar(Relic.lamp, title: const Text('梦境世界')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(28),
            child: Text('还没有意象。给梦加上一个意象后，就能在这里看见它。'),
          ),
        ),
      );
    final focus =
        groups.where((e) => e.name == choice).firstOrNull ?? groups.first;
    final name = focus.name;
    final ring = groups.take(6).toList();
    final shared = ProfilePeriod.groups(
      focus.dreams,
      (d) => d.symbols.keys.where((k) => k != name),
    );
    final high = DayGroup.select(p, name, factor, true),
        low = DayGroup.select(p, name, factor, false);
    final moods = ProfilePeriod.groups(
      focus.dreams,
      (d) => [if (d.mood != null) d.mood!.label],
    );
    final notes = focus.dreams.where((d) => d.highlight.isNotEmpty).toList();
    final seed = ring.fold<int>(
      1,
      (x, g) =>
          (x * 31 +
              g.name.runes.fold<int>(0, (n, r) => n + r) +
              g.dreams.length) %
          65521,
    );
    return Scaffold(
      appBar: StudioBar(form(name), title: const Text('梦境世界')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 48),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  scope.isDemo ? '林屿 · 虚拟档案' : '我的意象',
                  style: DreamType.section,
                ),
              ),
              Text('${p.nights} 夜  /  ${p.count} 场', style: DreamType.small),
            ],
          ),
          const SizedBox(height: 12),
          OrbitMap(
            seed: seed,
            relic: form(name),
            nodes: [
              for (final g in ring)
                (
                  name: g.name,
                  weight: g.dreams.length,
                  tint: moodColor(g.dreams.first.mood),
                ),
            ],
            onTap: (i) => setState(() => choice = ring[i].name),
          ),
          const SizedBox(height: 10),
          const Text(
            '横滑转动，点星球切换意象。大小随出现次数变化，颜色来自最近一场的情绪。',
            style: DreamType.small,
          ),
          const SizedBox(height: 12),
          DCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButton<String>(
                  value: name,
                  isExpanded: true,
                  menuMaxHeight: 360,
                  items: [
                    for (final g in groups)
                      DropdownMenuItem(
                        value: g.name,
                        child: Text(
                          '${g.name}   ·   ${g.dreams.length} 场',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (s) => setState(() => choice = s),
                ),
                Text(
                  '在 ${ProfilePeriod.nightsOf(focus.dreams)} 个夜晚出现。' +
                      (moods.isEmpty
                          ? '还没有标记情绪。'
                          : '情绪标注有${moods.take(3).map((e) => "${e.name} ${e.dreams.length} 场").join("、")}。'),
                  style: DreamType.body,
                ),
                Wrap(
                  spacing: 12,
                  children: [
                    TextButton(
                      onPressed: () => sources(name, focus.dreams),
                      child: const Text('回看原梦'),
                    ),
                    TextButton(
                      onPressed: () => explore(name),
                      child: const Text('关联知识'),
                    ),
                    if (ProfilePeriod.nightsOf(focus.dreams) >= 2)
                      TextButton(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => CompareDreams(focus),
                            ),
                          );
                          await refresh();
                        },
                        child: const Text('双夜对读'),
                      ),
                  ],
                ),
                if (shared.isNotEmpty) ...[
                  const Text('同一场梦里还出现过', style: DreamType.small),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final pair in shared.take(5))
                        ActionChip(
                          label: Text('${pair.name}  ${pair.dreams.length}'),
                          onPressed: () =>
                              sources('$name · ${pair.name}', pair.dreams),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 22),
          const Text('从白天到梦里', style: DreamType.section),
          const SizedBox(height: 10),
          DCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('哪些夜晚梦见了「$name」？', style: DreamType.body),
                Wrap(
                  spacing: 5,
                  children: [
                    for (final f in Factor.values)
                      ChoiceChip(
                        label: Text(f.label),
                        selected: f == factor,
                        onSelected: (_) => setState(() => factor = f),
                      ),
                  ],
                ),
                bar(factor.high, high, DreamColors.moon),
                bar(factor.low, low, DreamColors.dream),
                Text(
                  high.n < 3 || low.n < 3
                      ? '样本不足。两组各有至少 3 个夜晚才比较。'
                      : '两组相差 ${(100 * (high.rate - low.rate).abs()).toStringAsFixed(1)} 个百分点。差异只描述这些夜晚，不能推出因果。',
                  style: DreamType.body,
                ),
                const SizedBox(height: 8),
                Text(
                  '同夜多场只算一次。未打点或不属于这两组的 ${p.nights - high.n - low.n} 夜未参加比较。${factor == Factor.stress ? "压力高为 4–5 分，低为 1–2 分。" : ""}点进任一组查看原梦。',
                  style: DreamType.small,
                ),
                if (notes.isNotEmpty)
                  TextButton(
                    onPressed: () => sources('白天经历 · $name', notes),
                    child: Text('对照白天经历 · ${notes.length} 场'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _Meaning(key: ValueKey(name), name: name, scope: scope),
        ],
      ),
    );
  }
}

class _Meaning extends StatefulWidget {
  const _Meaning({super.key, required this.name, required this.scope});
  final String name;
  final AppScope scope;
  @override
  State<_Meaning> createState() => _MeaningState();
}

class _MeaningState extends State<_Meaning> {
  final input = TextEditingController();
  String get id => 'portrait.note.${widget.name}';
  bool ready = false;
  @override
  void initState() {
    super.initState();
    widget.scope.settings.get(id).then((v) {
      if (mounted)
        setState(() {
          input.text = v ?? '';
          ready = true;
        });
    });
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('我对这个意象的理解', style: DreamType.label),
        const SizedBox(height: 8),
        TextField(
          controller: input,
          enabled: ready,
          minLines: 2,
          maxLines: 5,
          maxLength: 300,
          decoration: const InputDecoration(hintText: '例如，海让我想起家乡。只保存在本机。'),
        ),
        Wrap(
          children: [
            TextButton(
              onPressed: !ready
                  ? null
                  : () async {
                      await widget.scope.settings.set(id, input.text.trim());
                      if (context.mounted) Crumbs.show(context, '已保存到个人词典');
                    },
              child: const Text('保存理解'),
            ),
            TextButton(
              onPressed: !ready
                  ? null
                  : () async {
                      await widget.scope.db.run(
                        'DELETE FROM app_settings WHERE key=?',
                        [id],
                      );
                      if (context.mounted) {
                        input.clear();
                        Crumbs.show(context, '已清除理解');
                      }
                    },
              child: const Text('清除'),
            ),
          ],
        ),
      ],
    ),
  );
}
