import 'sculpture.dart';
import 'account_switch.dart';
import 'common.dart' show TabSwitcherScope;
import 'moon_sea.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/client.dart';
import '../core/events.dart';
import '../core/models.dart';

import '../core/theme.dart';
import '../data/settings_repository.dart';
import '../platform/credentials.dart';
import '../services/app_scope.dart';
import 'create/dream_create.dart';
import 'create/retrospective.dart';
import 'library/library_page.dart';
import 'me/me_page.dart';
import 'read/knowledge_page.dart';
import 'read/read_page.dart';
import 'record/record_page.dart';
import 'settings/ai_settings_page.dart';
import 'widgets.dart';

/// 五个底部入口：记梦、梦库、读梦、创作、我的（S04 等）
/// 发布版按已实现的功能开放入口；“创作”保留在底部导航中，
/// 其中续写（F4.1）与卡片（F5.1）为初版内的可用功能。
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.slf});
  final AppScope slf;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with SingleTickerProviderStateMixin {
  late final _entry = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: 1,
  );

  AppScope get slf => widget.slf;
  late int _index = widget.slf.isDemo ? 2 : 0;
  bool _onboarded = true;
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    _checkOnboarding();
    slf.events.last.addListener(_onEvent);
  }

  @override
  void dispose() {
    slf.events.last.removeListener(_onEvent);
    _entry.dispose();
    super.dispose();
  }

  void _onEvent() {
    final e = slf.events.last.value;
    if (e == null || !mounted) return;
    Crumbs.show(context, e.message, error: e.kind == AppEventKind.problem);
  }

  Future<void> _checkOnboarding() async {
    final onboarded = await slf.settings.getBool('onboarded');
    if (!mounted) return;
    setState(() {
      _onboarded = onboarded;
      _checked = true;
    });
  }

  void _select(int i) {
    if (i == _index || !mounted) return;
    setState(() => _index = i);
    if (!MediaQuery.disableAnimationsOf(context)) _entry.forward(from: 0);
    slf.queueVersion.value++;
  }

  @override
  Widget build(BuildContext context) {
    if (!_checked) {
      return const Scaffold(
        body: Center(child: Sculpture(Relic.sail, size: 130)),
      );
    }
    if (!_onboarded) {
      return _Onboarding(
        slf: slf,
        onDone: () async {
          await slf.settings.setBool('onboarded', true);
          if (mounted) setState(() => _onboarded = true);
        },
      );
    }
    const pages = <Widget>[
      RecordPage(),
      LibraryPage(),
      ReadPage(),
      CreationsPage(),
      MePage(),
    ];
    return Scaffold(
      body: TabSwitcherScope(
        switchTab: _select,
        child: SafeArea(
          bottom: false,
          child: AnimatedBuilder(
            animation: _entry,
            builder: (context, child) {
              final t = Curves.easeOutCubic.transform(_entry.value);
              return Opacity(
                opacity: .65 + .35 * t,
                child: Transform.translate(
                  offset: Offset(0, 10 * (1 - t)),
                  child: child,
                ),
              );
            },
            child: IndexedStack(
              index: _index,
              children: [
                for (var i = 0; i < pages.length; i++)
                  TickerMode(enabled: i == _index, child: pages[i]),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: DreamColors.hairline)),
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: 1),
          child: NavigationBar(
            elevation: 0,
            selectedIndex: _index,
            onDestinationSelected: _select,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.graphic_eq_rounded),
                selectedIcon: Icon(Icons.graphic_eq_rounded),
                label: '记梦',
              ),
              NavigationDestination(
                icon: Icon(Icons.collections_bookmark_outlined),
                selectedIcon: Icon(Icons.collections_bookmark_rounded),
                label: '梦库',
              ),
              NavigationDestination(
                icon: Icon(Icons.auto_stories_outlined),
                selectedIcon: Icon(Icons.auto_stories),
                label: '读梦',
              ),
              NavigationDestination(
                icon: Icon(Icons.draw_outlined),
                selectedIcon: Icon(Icons.draw),
                label: '创作',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline),
                selectedIcon: Icon(Icons.person),
                label: '我的',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// S01 首次引导：只解释本地保存与云处理的区别，权限在实际操作时申请。
class _Onboarding extends StatefulWidget {
  const _Onboarding({required this.slf, required this.onDone});
  final AppScope slf;
  final Future<void> Function() onDone;

  @override
  State<_Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<_Onboarding> {
  int _step = 0;
  bool _loading = false;

  Future<void> _finish({
    bool loadSamples = false,
    bool configure = false,
  }) async {
    // 知识库与个人梦境分开加载：失败不影响记梦主流程（方案 §十二 加载失败降级）。
    unawaited(KnowledgeBootstrap.forScope(widget.slf).ensureLoaded());
    setState(() => _loading = true);
    if (loadSamples) {
      await widget.slf.samples.loadIfNeeded();
      // 示例梦默认不混入个人库（is_sample = 0 的过滤），
      // 因此载入后必须切到“示例展示模式”，否则用户点完立刻什么都看不到。
      widget.slf.state.setSampleMode(true);
    }
    await widget.onDone();
    if (!mounted) return;
    setState(() => _loading = false);
    if (configure && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => AiSettingsPage(slf: widget.slf)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const steps = [
      ('醒来，先留住梦。', '点一下就能录音。也可以只写几个词，等清醒以后再回来补全。', Relic.sail),
      ('你的梦，由你保管', '录音和文字保存在本机。只有在你配置服务并授权后，才会发送对应的音频或文字。', Relic.lamp),
      ('从哪里开始？', '可以直接记下第一场梦，或先翻翻示例。示例会单独标注，不计入个人回顾。', Relic.books),
    ];
    final item = steps[_step];
    final height = (MediaQuery.sizeOf(context).width / 1.5).clamp(190.0, 375.0);
    final time = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 310);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 20),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 10, 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.wb_twilight_rounded,
                    size: 26,
                    color: DreamColors.dream,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      '梦境档案员',
                      style: DreamType.section.copyWith(letterSpacing: 1.4),
                    ),
                  ),
                  TextButton(
                    onPressed: _loading ? null : () => _finish(),
                    child: const Text('跳过', style: DreamType.small),
                  ),
                ],
              ),
            ),
            AnimatedSwitcher(
              duration: time,
              child: MoonSea(
                height: height,
                relic: item.$3,
                key: ValueKey(_step),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      for (int i = 0; i < 3; i++)
                        AnimatedContainer(
                          duration: time,
                          width: _step == i ? 27 : 7,
                          height: 5,
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: _step == i
                                ? DreamColors.dream
                                : DreamColors.hairline,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  AnimatedSwitcher(
                    duration: time,
                    child: Column(
                      key: ValueKey(_step),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.$1,
                          style: DreamType.pageTitle.copyWith(fontSize: 28),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          item.$2,
                          style: DreamType.body.copyWith(
                            color: DreamColors.textDim,
                            height: 1.7,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  FilledButton(
                    onPressed: _loading
                        ? null
                        : () {
                            if (_step < 2) {
                              setState(() => _step++);
                            } else {
                              _finish();
                            }
                          },
                    child: Text(_step == 2 ? '开始记梦' : '继续'),
                  ),
                  if (_step == 0 || _step == 2)
                    const AccountSwitch(compact: true),
                  if (_step == 2) ...[
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: _loading
                          ? null
                          : () => _finish(loadSamples: true),
                      child: const Text('先看看示例梦'),
                    ),
                    TextButton(
                      onPressed: _loading
                          ? null
                          : () => _finish(configure: true),
                      child: const Text('配置 AI 服务'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CreationsPage extends StatefulWidget {
  const CreationsPage({super.key});

  @override
  State<CreationsPage> createState() => _CreationsPageState();
}

class _CreationsPageState extends State<CreationsPage> {
  late final _owner = AppScope.of(context);
  List<Creation> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    _owner.queueVersion.addListener(_load);
  }

  @override
  void dispose() {
    _owner.queueVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final slf = _owner;
    final items = await slf.misc.creations();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 40),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 14, 18, 6),
              child: GalleryTitle('创作', '让梦有另一种结尾', Relic.prism),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                children: [
                  _EntryCard(
                    icon: Icons.draw_rounded,
                    title: '梦境续写',
                    subtitle: '为没做完的梦，写三个结尾',
                    featured: true,
                    onTap: () => _pick(PickMode.continueDream),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _EntryCard(
                          icon: Icons.style_outlined,
                          title: '梦境卡片',
                          subtitle: '脱敏后分享',
                          onTap: () => _pick(PickMode.card),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _EntryCard(
                          icon: Icons.auto_stories_outlined,
                          title: '年报与连载',
                          subtitle: '回看系列故事',
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const Retrospective(),
                              ),
                            );
                            if (mounted) _load();
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Section(
              title: '作品',
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : _items.isEmpty
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('保存的续写和卡片会放在这里。', style: DreamType.small),
                        TextButton.icon(
                          onPressed: () => context
                              .findAncestorStateOfType<_AppShellState>()
                              ?._select(1),
                          icon: const Icon(
                            Icons.collections_bookmark_outlined,
                            size: 18,
                          ),
                          label: const Text('去梦库挑一场梦'),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        for (final c in _items) ...[
                          _CreationTile(
                            creation: c,
                            onOpen: () => _open(c),
                            onDelete: () async {
                              final ok = await confirmDialog(
                                context,
                                title: '删除这件作品？',
                                body: '只删除作品本身，源梦不受影响。',
                                confirmLabel: '删除',
                                danger: true,
                              );
                              if (!ok) return;
                              await _owner.misc.deleteCreation(c.id);
                              _load();
                            },
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),
            ),
            if (_items.isNotEmpty)
              const Section(child: InlineHint('创作与原梦分开保存，AI 生成的内容会标明来源。')),
          ],
        ),
      ),
    );
  }

  Future<void> _pick(PickMode mode) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PickDreamPage(mode: mode)),
    );
    if (mounted) _load();
  }

  Future<void> _open(Creation c) async {
    if (c.typeEnum == CreationType.continuation) {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => ContinuationView(creation: c)));
    } else {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => CardPreviewPage(creation: c)));
    }
    _load();
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.featured = false,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  final bool featured;
  @override
  Widget build(BuildContext context) {
    final warm = icon == Icons.style_outlined;
    return DCard(
      onTap: onTap,
      color: featured
          ? DreamColors.moon
          : warm
          ? DreamColors.apricot
          : DreamColors.sage,
      border: Colors.transparent,
      child: featured
          ? Row(
              children: [
                const Icon(Icons.draw_outlined, color: Colors.white, size: 30),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: DreamType.section.copyWith(color: Colors.white),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        subtitle,
                        style: DreamType.small.copyWith(
                          color: const Color(0xffe1f3e9),
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.arrow_forward_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Icon(
                    icon,
                    color: warm ? DreamColors.dream : DreamColors.moon,
                    size: 24,
                  ),
                ),
                const SizedBox(height: 12),
                Text(title, style: DreamType.section),
                const SizedBox(height: 3),
                Text(subtitle, style: DreamType.small),
              ],
            ),
    );
  }
}

class _CreationTile extends StatelessWidget {
  const _CreationTile({
    required this.creation,
    required this.onOpen,
    required this.onDelete,
  });
  final Creation creation;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = creation;
    return DCard(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DPill(c.typeEnum.label, color: DreamColors.dream),
              const SizedBox(width: 6),
              if (c.isAiGenerated)
                const DPill('AI 生成', color: DreamColors.moon),
              const Spacer(),
              if (c.dreamId != null)
                Text('源梦 #${c.dreamId}', style: DreamType.small),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            c.title ?? c.contentText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            c.contentText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: DreamType.small,
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                _fmt(c.createdAt),
                style: DreamType.small.copyWith(fontSize: 12),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('删除'),
                style: TextButton.styleFrom(
                  foregroundColor: DreamColors.textDim,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _fmt(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    return '${d.month}月${d.day}日 ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}

/// 服务标识展示
String serviceLabel(ServiceConfig? cfg) =>
    cfg == null || !cfg.isConfigured ? '未配置' : cfg.label;

/// 凭据展示
String maskedKey(String? key) => CredentialStore.mask(key);

/// 统一使用设置仓库的许可版本
String get currentConsentVersion => SettingsRepository.consentVersion;
