import 'dart:convert';

import 'package:flutter/material.dart';

import '../../ai/errors.dart';
import '../../ai/reading_archive.dart';
import '../../ai/personal_reading.dart';
import '../../core/theme.dart';
import '../../services/app_scope.dart';
import '../library/dream_detail.dart';
import '../record/draft_flow.dart' show ensureConsent;
import '../record/pre_sleep_page.dart';
import '../settings/ai_settings_page.dart';
import '../sculpture.dart';
import '../widgets.dart';
import '../common.dart' show LoadingBox;
import 'knowledge_page.dart';
import 'multi_lens_page.dart';

class ReadingEntry extends StatelessWidget {
  const ReadingEntry({super.key, this.pinned});
  final String? pinned;
  @override
  Widget build(BuildContext context) => DCard(
    border: DreamColors.moon.withValues(alpha: .32),
    onTap: () => Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => ReadingPicker(pinned: pinned))),
    child: Row(
      children: [
        const Icon(
          Icons.auto_awesome_outlined,
          color: DreamColors.moon,
          size: 25,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                pinned == null ? 'AI 个性化解梦' : '带上这张卡，选一场梦',
                style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 3),
              Text(
                pinned == null ? '对照画像、旧梦、打点与知识图谱' : '按资料权限作文本对照或启发提问',
                style: DreamType.small,
              ),
            ],
          ),
        ),
        const Icon(Icons.chevron_right, size: 19),
      ],
    ),
  );
}

class ReadingPicker extends StatefulWidget {
  const ReadingPicker({super.key, this.pinned});
  final String? pinned;
  @override
  State<ReadingPicker> createState() => _PickerState();
}

class _PickerState extends State<ReadingPicker> {
  List<({int id, String name, String night})>? data;
  String query = '';
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final scope = AppScope.of(context);
    try {
      await KnowledgeBootstrap.forScope(scope).ensureLoaded();
      final result = await ReadingArchive(
        scope.db,
        scope.kb,
      ).list(pinned: widget.pinned);
      if (mounted)
        setState(() {
          data = result;
          failed = false;
        });
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown =
        data
            ?.where((e) => e.name.contains(query) || e.night.contains(query))
            .toList() ??
        [];
    return Scaffold(
      appBar: StudioBar(Relic.orbit, title: const Text('选择一场梦')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.pinned == null
                    ? '选择想理解的那一晚。只显示本档案已归档的原梦。'
                    : '优先列出与这张资料卡相关的梦。请核对后选择。',
                style: DreamType.small,
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: '搜索标题或日期',
                ),
                onChanged: (v) => setState(() => query = v.trim()),
              ),
              const SizedBox(height: 12),
              if (failed)
                TextButton(onPressed: load, child: const Text('读取失败，点此重试'))
              else if (data == null)
                const LoadingBox(height: 180)
              else if (shown.isEmpty) ...[
                InlineHint(
                  data!.isEmpty ? '先到「记梦」保存一场梦。也可以在「我的」进入演示账号体验。' : '换个词或日期试试。',
                ),
                OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('返回读梦'),
                ),
              ] else
                Expanded(
                  child: ListView.separated(
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final d = shown[i];
                      return DCard(
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => PersonalReadingPage(
                                dreamId: d.id,
                                pinned: widget.pinned,
                              ),
                            ),
                          );
                          if (mounted) await load();
                        },
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    d.night,
                                    style: DreamType.small.copyWith(
                                      color: DreamColors.moon,
                                    ),
                                  ),
                                  Text(
                                    d.name,
                                    style: DreamType.body,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right),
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
  }
}

class PersonalReadingPage extends StatefulWidget {
  const PersonalReadingPage({super.key, required this.dreamId, this.pinned});
  final int dreamId;
  final String? pinned;
  @override
  State<PersonalReadingPage> createState() => _PersonalReadingState();
}

class _PersonalReadingState extends State<PersonalReadingPage> {
  late final scope = AppScope.of(context);
  late final archive = ReadingArchive(scope.db, scope.kb);
  final scroll = ScrollController();
  int days = 90, seq = 0;
  String? pin;
  ReadingPlan? plan;
  Set<String> chosen = {};
  Map<String, String>? output;
  String? raw, error;
  String phase = '';
  bool loading = true, running = false, saved = false, care = false;
  @override
  void initState() {
    super.initState();
    pin = widget.pinned;
    load(restore: true);
  }

  @override
  void dispose() {
    seq++;
    scroll.dispose();
    super.dispose();
  }

  void toTop() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> load({bool restore = false, bool retain = false}) async {
    final token = ++seq;
    if (!mounted) return;
    setState(() {
      loading = true;
      running = false;
      error = null;
      care = false;
    });
    try {
      await KnowledgeBootstrap.forScope(scope).ensureLoaded();
      final prior = restore ? await archive.saved(widget.dreamId) : null;
      if (!mounted || token != seq) return;
      final row =
          prior != null &&
              (widget.pinned == null || prior['pinned'] == widget.pinned)
          ? prior
          : null;
      if (row != null) {
        days = row['days'] as int;
        pin = row['pinned'] as String?;
      }
      final p = await archive.load(widget.dreamId, days: days, pinned: pin);
      if (!mounted || token != seq) return;
      final previous = plan;
      var selected = Set<String>.of(p.recommended);
      Map<String, String>? value;
      String? cached;
      bool kept = false;
      if (row != null) {
        try {
          final ids = (jsonDecode(row['selection'] as String) as List)
              .cast<String>()
              .toSet();
          if (p.digest(ids) == row['fingerprint']) {
            final old = row['result'] as String;
            value = ReadingRequest(p, ids).validate(old);
            cached = old;
            selected = ids;
            kept = true;
          }
        } catch (_) {}
        if (value == null) error = '已存解读的材料已变化，请核对后重新生成。';
      } else if (retain &&
          previous != null &&
          previous.digest(chosen) == p.digest(chosen)) {
        selected = Set.of(chosen);
        value = output;
        cached = raw;
        kept = saved;
      } else if (retain && previous != null) {
        error = '依据已更新，已重新匹配材料。';
      }
      if (widget.pinned != null &&
          !p.items.values.any((s) => s.card?.id == widget.pinned)) {
        error = '这张资料卡已更新或暂不可用，已按原梦重新匹配。';
      }
      setState(() {
        plan = p;
        chosen = selected;
        output = value;
        raw = cached;
        saved = kept;
        loading = false;
      });
    } catch (e) {
      if (!mounted || token != seq) return;
      setState(() {
        loading = false;
        plan = null;
        care = e is ReadingIssue && e.care;
        error = e is ReadingIssue ? e.message : '未能读取这场梦，请稍后重试。';
      });
    }
  }

  Future<void> open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) await load(retain: true);
  }

  void select(ReadingSource item, bool include) {
    if (running) return;
    if (include &&
        item.public &&
        plan!.pick(chosen).values.where((e) => e.public).length >= 5) {
      Crumbs.show(context, '最多选择 5 张资料卡，请先取消一张。');
      return;
    }
    setState(() {
      if (include) {
        chosen.add(item.key);
        if (item.parent != null) chosen.add(item.parent!);
      } else {
        chosen.remove(item.key);
        chosen.removeAll(
          plan!.items.values
              .where((v) => v.parent == item.key)
              .map((v) => v.key),
        );
      }
      error = null;
    });
  }

  Future<void> showSource(ReadingSource item) async {
    if (running) return;
    if (item.card != null) {
      await open(KnowledgeCardPage(cardId: item.card!.id));
      return;
    }
    if (item.log != null) {
      await open(PreSleepPage(initialDate: item.log!.logDate));
      return;
    }
    if (item.dream != null) {
      await open(DreamDetailPage(dreamId: item.dream!.id));
      return;
    }
    final id = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: .82,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('本次画像的来源', style: DreamType.section),
              const SizedBox(height: 8),
              Text(item.body, style: DreamType.small),
              const Divider(),
              Expanded(
                child: ListView.builder(
                  itemCount: item.members.length,
                  itemBuilder: (_, i) {
                    final d = item.members[i];
                    return ListTile(
                      title: Text(
                        d.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${d.night} · ${d.mood?.label ?? "未标情绪"} · ${d.symbols.keys.take(3).join("、")}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(ctx, d.id),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (id != null && mounted) await open(DreamDetailPage(dreamId: id));
  }

  Future<bool> approval(ReadingRequest req, String host) async {
    return await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (ctx) => FractionallySizedBox(
            heightFactor: .88,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('确认本次发送内容', style: DreamType.section),
                    Text(req.materialSummary, style: DreamType.small),
                    const SizedBox(height: 8),
                    Text(
                      '接收方 $host。先检查所选个人片段，再结合资料生成。格式错误时最多重试一次。已替换部分姓名和联系方式，仍可能含有可识别的细节。',
                      style: DreamType.small,
                    ),
                    const Divider(),
                    Expanded(
                      child: ListView(
                        children: [
                          for (final s in req.sources.values) ...[
                            Text(
                              '${s.key} · ${s.group}',
                              style: DreamType.body.copyWith(
                                color: DreamColors.moon,
                              ),
                            ),
                            SelectableText(
                              s.payload.values.whereType<String>().join('\n'),
                              style: DreamType.small,
                            ),
                            const SizedBox(height: 14),
                          ],
                        ],
                      ),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('同意发送并生成'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('返回调整材料'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ) ??
        false;
  }

  Future<void> run() async {
    if (running || plan == null) return;
    final token = ++seq;
    bool active() => mounted && token == seq;
    final req = ReadingRequest(plan!, chosen);
    setState(() {
      running = true;
      phase = '核对材料';
      error = null;
      care = false;
    });
    try {
      final (cfg, key) = await scope.configAndKey();
      if (!active()) return;
      if (!scope.isDemo) {
        if (!cfg.isConfigured || cfg.chatModel.trim().isEmpty)
          throw const ReadingIssue('请先连接文本模型服务或填写体验码。材料可继续离线查看。');
        if (cfg.provider != 'mock' && (key == null || key.trim().isEmpty))
          throw const ReadingIssue('请在 AI 服务设置填写密钥或体验码。材料可继续离线查看。');
        if (!await ensureConsent(context, 'text') || !active()) return;
        if (!await approval(
              req,
              cfg.isExperience
                  ? '开发者网关转交 DeepSeek，本次预计使用 2 至 3 次文本额度'
                  : '${cfg.label} · ${Uri.parse(cfg.baseUrl).origin} · ${cfg.chatModel}',
            ) ||
            !active())
          return;
      }
      final result = await PersonalReading(archive, scope.client).run(
        req,
        cfg: cfg,
        apiKey: key,
        demo: scope.isDemo,
        active: active,
        step: (label) {
          if (active()) setState(() => phase = label);
        },
      );
      if (!active()) return;
      final parsed = req.validate(result);
      toTop();
      setState(() {
        raw = result;
        output = parsed;
        saved = false;
      });
    } catch (e) {
      if (!active()) return;
      setState(() {
        toTop();
        care = e is ReadingIssue && e.care;
        error = e is ReadingIssue
            ? e.message
            : e is AiException
            ? switch (e.code) {
                AiErrorCode.unauthorized => '密钥或体验码无效，请检查服务设置。',
                AiErrorCode.notConfigured => '请先配置文本模型服务。',
                AiErrorCode.revoked => '授权或服务配置已变化，请重新确认。',
                AiErrorCode.rateLimited => '请求较多，请稍后再试。',
                AiErrorCode.quota => '可用额度已用完。请在 AI 服务设置中查询体验额度，或切换自接 API。',
                AiErrorCode.badResponse when e.status == 413 =>
                  '本次材料过长，请减少勾选后重试。',
                _ => '模型暂未返回可用结果，已保留你的选择。',
              }
            : '本次未完成。材料已保留，请刷新后重试。';
      });
    } finally {
      if (active()) setState(() => running = false);
    }
  }

  Future<void> save() async {
    if (raw == null || saved || running) return;
    setState(() {
      phase = '正在本地保存';
      running = true;
    });
    try {
      await archive.save(plan!, chosen, raw!);
      if (mounted) {
        setState(() => saved = true);
        Crumbs.show(context, scope.isDemo ? '已保存在本次演示中' : '已保存到这场梦');
      }
    } catch (_) {
      if (mounted) {
        await load(retain: true);
        if (mounted) Crumbs.show(context, '保存失败，请检查材料与可用空间。', error: true);
      }
    } finally {
      if (mounted) setState(() => running = false);
    }
  }

  Future<void> delete() async {
    if (!await confirmDialog(
          context,
          title: '删除这份解读？',
          body: '原梦、画像、睡前打点和资料卡都会保留。',
          confirmLabel: '删除',
        ) ||
        !mounted)
      return;
    await archive.forget(widget.dreamId);
    if (mounted) await load();
  }

  Widget sourceRow(ReadingSource s, {bool expand = false}) {
    final enabled = s.parent == null || chosen.contains(s.parent);
    return Opacity(
      opacity: enabled ? 1 : .55,
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        color: DreamColors.raised.withValues(alpha: .66),
        elevation: 0,
        child: ExpansionTile(
          key: ValueKey('${s.key}${s.label}$days'),
          initiallyExpanded: expand,
          tilePadding: const EdgeInsets.only(left: 4, right: 12),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          leading: s.key == 'P1'
              ? const SizedBox(
                  width: 44,
                  child: Icon(
                    Icons.nights_stay_outlined,
                    color: DreamColors.moon,
                  ),
                )
              : Checkbox(
                  value: chosen.contains(s.key) && enabled,
                  onChanged: running || !enabled
                      ? null
                      : (v) => select(s, v ?? false),
                ),
          shape: const Border(),
          collapsedShape: const Border(),
          title: Text(
            s.label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            enabled ? s.reason : '需先选中对应的旧梦',
            style: DreamType.small,
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(s.body, style: DreamType.body.copyWith(height: 1.65)),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: running ? null : () => showSource(s),
                icon: const Icon(Icons.open_in_new, size: 15),
                label: Text(
                  s.members.isNotEmpty
                      ? '核对画像来源'
                      : s.public
                      ? '查看资料与出处'
                      : s.log != null
                      ? '查看打点'
                      : '核对原梦',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> heading(String name, String note) => [
    const SizedBox(height: 16),
    Text(name, style: DreamType.section),
    const SizedBox(height: 4),
    Text(note, style: DreamType.small),
    const SizedBox(height: 10),
  ];
  List<Widget> materials(ReadingPlan p) {
    final rows = p.items.values;
    final count = rows.where((s) => s.public && chosen.contains(s.key)).length;
    return [
      sourceRow(p.items['P1']!),
      if (p.topics.isNotEmpty)
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final t in p.topics.take(5))
              DPill(t, color: DreamColors.moon, dense: true),
          ],
        ),
      ...heading('个人画像', '统计到前一夜，不含这场梦。'),
      Wrap(
        spacing: 8,
        children: [
          for (final d in [30, 90, 0])
            ChoiceChip(
              label: Text(d == 0 ? '全部' : '前 $d 夜'),
              selected: d == days,
              onSelected: running
                  ? null
                  : (v) {
                      if (v) {
                        days = d;
                        load();
                      }
                    },
            ),
        ],
      ),
      const SizedBox(height: 8),
      if (p.items['A1'] != null)
        sourceRow(p.items['A1']!, expand: true)
      else
        DCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('画像积累进度', style: DreamType.section),
              const SizedBox(height: 10),
              for (final row in [
                ('此前的梦', p.profileCount, 5),
                ('不同夜晚', p.nights, 3),
              ]) ...[
                Text(
                  '${row.$1}    ${row.$2} / ${row.$3}',
                  style: DreamType.small,
                ),
                const SizedBox(height: 5),
                LinearProgressIndicator(
                  value: (row.$2 / row.$3).clamp(0.0, 1.0),
                  borderRadius: BorderRadius.circular(5),
                  minHeight: 6,
                  color: DreamColors.moon,
                  backgroundColor: DreamColors.raised,
                ),
                const SizedBox(height: 10),
              ],
              Text(p.nextStep, style: DreamType.small),
            ],
          ),
        ),
      ...heading('同夜经历', '仅使用 ${p.anchor.night} 的打点。'),
      if (p.items['D0'] != null)
        sourceRow(p.items['D0']!, expand: true)
      else ...[
        const InlineHint('没有可用于本次解读的同夜打点。不会用其他日期代替。'),
        TextButton.icon(
          onPressed: running
              ? null
              : () => open(PreSleepPage(initialDate: p.anchor.night)),
          icon: const Icon(Icons.event_note),
          label: const Text('查看或补记这一天'),
        ),
      ],
      ...heading('相似旧梦', '按共同意象从此前的归档中选择，最多三个不同夜晚。旧梦的打点可单独勾选。'),
      if (!p.items.containsKey('H1')) const InlineHint('未找到共享线索的旧梦，本次跳过跨梦比较。'),
      for (final h in rows.where((e) => e.key.startsWith('H'))) ...[
        sourceRow(h),
        for (final d in rows.where((e) => e.parent == h.key))
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: sourceRow(d),
          ),
      ],
      ...heading(
        '知识图谱 · 已选 $count / 5',
        '已核验的原文可用于文本对照。背景导读与个人联想仅启发提问，不作为判断你的依据。',
      ),
      if (!rows.any((e) => e.public)) const InlineHint('没有匹配到可用资料，不会套用其他意象。'),
      for (final c in rows.where((e) => e.public)) sourceRow(c),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: running
            ? null
            : () => open(MultiLensPage(dreamId: p.anchor.id)),
        icon: const Icon(Icons.notes),
        label: const Text('只观察这场梦'),
      ),
    ];
  }

  List<Widget> report(ReadingRequest req) {
    final ans = output!;
    return [
      Text(req.plan.anchor.name, style: DreamType.pageTitle),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 5,
        children: [
          DPill(scope.isDemo ? '本地演示' : 'AI 生成 · 假说', color: DreamColors.moon),
          DPill(req.plan.anchor.night),
          DPill('${ans.length} 个视角'),
        ],
      ),
      const SizedBox(height: 10),
      Text('本次材料　${req.materialSummary}', style: DreamType.small),
      const SizedBox(height: 8),
      const InlineHint('解读供参考。点来源可核对原话与资料。'),
      const SizedBox(height: 14),
      // Put the cross-source reading before the individual observations.
      for (final l in [
        ...req.lenses.where((v) => v.id == 'link'),
        ...req.lenses.where((v) => v.id != 'link'),
      ]) ...[
        DCard(
          border: l.id == 'link'
              ? DreamColors.moon.withValues(alpha: .55)
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l.title,
                style: DreamType.section.copyWith(
                  color: l.id.startsWith('ask')
                      ? DreamColors.gold
                      : DreamColors.moon,
                ),
              ),
              const SizedBox(height: 8),
              SelectableText(
                ans[l.id]!,
                style: DreamType.body.copyWith(height: 1.7),
              ),
              if (l.id == 'day' || l.id == 'contrast') ...[
                const SizedBox(height: 8),
                const Text('同夜的梦共用打点。原文没写的细节，请当作联想。', style: DreamType.small),
                if (req.sources.containsKey('D0'))
                  ExpansionTile(
                    title: const Text('核对原梦和当天经历', style: DreamType.small),
                    tilePadding: EdgeInsets.zero,
                    children: [
                      for (final key in ['P1', 'D0'])
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            req.sources[key]!.group,
                            style: DreamType.small.copyWith(
                              color: DreamColors.moon,
                            ),
                          ),
                          subtitle: Text(
                            key == 'P1'
                                ? req.sources[key]!.body.split('\n').first
                                : req.sources[key]!.body,
                            style: DreamType.small,
                          ),
                        ),
                    ],
                  ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final ref in l.refs)
                    ActionChip(
                      avatar: const Icon(Icons.open_in_new, size: 13),
                      label: Text(
                        '$ref · ${excerpt(req.sources[ref]!.label, 10)}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      onPressed: running
                          ? null
                          : () => showSource(req.sources[ref]!),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
      if (!req.sources.containsKey('A1') ||
          req.history.isEmpty ||
          !req.sources.containsKey('D0') ||
          !req.cards.any((c) => !c.promptOnly))
        InlineHint(
          '本次未使用${[if (!req.sources.containsKey("A1")) "画像统计", if (req.history.isEmpty) "旧梦", if (!req.sources.containsKey("D0")) "同夜打点", if (!req.cards.any((c) => !c.promptOnly)) "可引用的外部原文"].join("、")}。未选中或材料不足的部分会留空。',
        ),
      if (saved)
        TextButton.icon(
          onPressed: running ? null : delete,
          icon: const Icon(Icons.delete_outline),
          label: const Text('删除这份解读'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = plan;
    final req = p == null ? null : ReadingRequest(p, chosen);
    final result = output != null;
    return Scaffold(
      appBar: StudioBar(
        Relic.orbit,
        title: const Text('个性化解梦'),
        actions: [
          IconButton(
            tooltip: '重新读取',
            icon: const Icon(Icons.refresh),
            onPressed: running ? null : () => load(restore: true),
          ),
        ],
      ),
      body: loading
          ? const LoadingBox(height: 280)
          : ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 40),
              children: [
                if (error != null) ...[
                  InlineHint(error!),
                  if (care)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: Text(
                        '先照顾好当下的感受。你可以停止回想，向信任的人倾诉。如有现实紧急危险，请联系当地紧急服务。',
                      ),
                    )
                  else if (!scope.isDemo)
                    TextButton(
                      onPressed: running
                          ? null
                          : () => open(AiSettingsPage(slf: scope)),
                      child: const Text('检查 AI 服务设置'),
                    ),
                  const SizedBox(height: 10),
                ],
                if (p != null && req != null) ...[
                  if (result)
                    ...report(req)
                  else ...[
                    Text('这次想带上哪些线索？', style: DreamType.pageTitle),
                    const SizedBox(height: 7),
                    Text(
                      scope.isDemo ? '可展开核对内容，本次演示不联网。' : '在本机筛选，确认后才会发送。',
                      style: DreamType.small,
                    ),
                    const SizedBox(height: 14),
                    if (!scope.isDemo)
                      FutureBuilder<String?>(
                        future: scope.settings.get('service_provider'),
                        builder: (_, snapshot) => snapshot.data == 'mock'
                            ? TextButton.icon(
                                onPressed: running
                                    ? null
                                    : () => open(AiSettingsPage(slf: scope)),
                                icon: const Icon(Icons.settings_outlined),
                                label: const Text('当前为模拟接口，设置真实 AI 服务'),
                              )
                            : const SizedBox.shrink(),
                      ),
                    DCard(
                      color: DreamColors.sage,
                      border: Colors.transparent,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.profileCount == 0 ? '从第一场梦开始' : '本次选材',
                            style: DreamType.section,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            req.materialSummary,
                            style: DreamType.body.copyWith(fontSize: 15),
                          ),
                          if (!p.items.containsKey('A1')) ...[
                            const SizedBox(height: 8),
                            const Text(
                              '样本不足，暂不归纳长期规律。',
                              style: DreamType.small,
                            ),
                          ],
                          Wrap(
                            spacing: 10,
                            children: [
                              TextButton(
                                onPressed: running
                                    ? null
                                    : () => setState(() => chosen = {'P1'}),
                                child: const Text('只选本梦'),
                              ),
                              TextButton(
                                onPressed: running
                                    ? null
                                    : () => setState(
                                        () => chosen = {...p.recommended},
                                      ),
                                child: const Text('恢复推荐'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    ...materials(p),
                  ],
                ],
              ],
            ),
      bottomNavigationBar: p == null || loading || req == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: running
                    ? TaskProgress(
                        label: phase,
                        onCancel: result
                            ? null
                            : () {
                                setState(() {
                                  seq++;
                                  running = false;
                                });
                                Crumbs.show(context, '已取消后续处理，已发送的请求无法撤回');
                              },
                      )
                    : result
                    ? Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                toTop();
                                setState(() {
                                  output = null;
                                  raw = null;
                                  saved = false;
                                  error = null;
                                });
                              },
                              child: const Text('调整材料'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              onPressed: saved ? null : save,
                              child: Text(saved ? '已保存' : '保存解读'),
                            ),
                          ),
                        ],
                      )
                    : FilledButton.icon(
                        onPressed: run,
                        icon: const Icon(Icons.auto_awesome, size: 18),
                        label: Text(
                          '${scope.isDemo ? "本地演示" : "预览并解梦"} · ${req.sources.length} 项材料',
                        ),
                      ),
              ),
            ),
    );
  }
}
