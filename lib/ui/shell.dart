import 'sculpture.dart';
import 'account_switch.dart';
import 'moon_sea.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/client.dart';
import '../core/events.dart';
import '../core/models.dart';
import '../core/notices.dart';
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
      body: SafeArea(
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
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          if (i == _index) return;
          setState(() => _index = i);
          if (!MediaQuery.disableAnimationsOf(context)) _entry.forward(from: 0);
          slf.queueVersion.value++;
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.mic_none),
            selectedIcon: Icon(Icons.mic),
            label: '记梦',
          ),
          NavigationDestination(
            icon: Icon(Icons.nightlight_outlined),
            selectedIcon: Icon(Icons.nightlight),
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
      ('醒来，先留住梦', '点一下就能录音。也可以只写几个词，等清醒以后再回来补全。', Relic.sail),
      ('你的梦，由你保管', '录音和文字保存在本机。只有在你配置服务并授权后，才会发送对应的音频或文字。', Relic.lamp),
      ('从哪里开始？', '可以直接记下第一场梦，或先翻翻示例。示例会单独标注，不计入个人回顾。', Relic.books),
    ];
    final item = steps[_step];
    final height = (MediaQuery.sizeOf(context).height * .48).clamp(
      235.0,
      460.0,
    );
    final time = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 310);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 20),
          children: [
            Stack(
              children: [
                AnimatedSwitcher(
                  duration: time,
                  child: MoonSea(
                    height: height,
                    relic: item.$3,
                    key: ValueKey(_step),
                  ),
                ),
                Positioned(
                  top: 12,
                  left: 22,
                  child: Text(
                    '梦境档案员',
                    style: DreamType.body.copyWith(letterSpacing: 2),
                  ),
                ),
                Positioned(
                  top: 0,
                  right: 12,
                  child: TextButton(
                    onPressed: _loading ? null : () => _finish(),
                    child: const Text(
                      '跳过',
                      style: TextStyle(color: DreamColors.text),
                    ),
                  ),
                ),
              ],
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
                                ? DreamColors.gold
                                : DreamColors.raised,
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
                          style: DreamType.pageTitle.copyWith(fontSize: 26),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
              child: const GalleryTitle('创作', '让梦有另一种结尾', Relic.prism),
            ),
            Section(
              child: Row(
                children: [
                  Expanded(
                    child: _EntryCard(
                      icon: Icons.route_outlined,
                      title: '梦境续写',
                      subtitle: '续写三种走向',
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const PickDreamPage(
                              mode: PickMode.continueDream,
                            ),
                          ),
                        );
                        _load();
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _EntryCard(
                      icon: Icons.style_outlined,
                      title: '梦境卡片',
                      subtitle: '脱敏后分享',
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                const PickDreamPage(mode: PickMode.card),
                          ),
                        );
                        _load();
                      },
                    ),
                  ),
                ],
              ),
            ),
            Section(
              child: DCard(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const Retrospective()),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.auto_stories_outlined, color: DreamColors.moon),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text('年度梦报与梦境连载', style: DreamType.section),
                    ),
                    Icon(Icons.chevron_right),
                  ],
                ),
              ),
            ),
            Section(
              title: '作品',
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : _items.isEmpty
                  ? NoticeView(
                      notice: DreamNotice.e26,
                      onPrimary: () async {
                        final shell = context
                            .findAncestorStateOfType<_AppShellState>();
                        shell?.setState(() => shell._index = 1);
                      },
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
            const Section(child: InlineHint('续写、解读与原梦分别保存；AI 生成的作品会永久标记来源。')),
          ],
        ),
      ),
    );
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
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return DCard(
      onTap: onTap,
      color: DreamColors.raised,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: DreamColors.dream, size: 26),
          const SizedBox(height: 12),
          Text(
            title,
            style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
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
