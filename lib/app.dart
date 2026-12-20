import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'dart:async';

import 'core/theme.dart';
import 'data/lin_yu.dart';
import 'ui/read/knowledge_page.dart';
import 'services/app_scope.dart';
import 'ui/shell.dart';

class DreamArchiveApp extends StatefulWidget {
  const DreamArchiveApp({super.key, required this.slf});
  final AppScope slf;

  @override
  State<DreamArchiveApp> createState() => _DreamArchiveAppState();
}

class _DreamArchiveAppState extends State<DreamArchiveApp> {
  AppScope? _demo;
  AppScope get _active => _demo ?? widget.slf;
  bool _busy = false;
  final _messages = GlobalKey<ScaffoldMessengerState>();
  final _demoMessages = GlobalKey<ScaffoldMessengerState>();

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    final previous = _demo;
    AppScope? fresh;
    try {
      if (previous == null) {
        fresh = await AppScope.boot(demo: true);
        await LinYu.populate(dreams: fresh.dreams, now: DateTime.now());
        await fresh.installDemoAudio();
        await KnowledgeBootstrap.forScope(fresh).ensureLoaded();
        fresh.state.reduceMotion = widget.slf.state.reduceMotion;
        if (!mounted) {
          await fresh.closeDemo();
          return;
        }
      }
      setState(() => _demo = fresh);
      await WidgetsBinding.instance.endOfFrame;
      if (previous != null) {
        await previous.closeDemo();
      }
    } catch (_) {
      if (fresh != null && !identical(fresh, _demo)) {
        await fresh.closeDemo();
      }
      if (mounted) {
        _messages.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              previous == null
                  ? '演示档案加载失败，个人数据未变。请重试。'
                  : '已返回个人档案，演示临时文件清理未完成。',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    final demo = _demo;
    if (demo != null) unawaited(demo.closeDemo());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = _active;
    return ArchiveHost(
      scope: current,
      toggle: _toggle,
      child: ListenableBuilder(
        listenable: current.state,
        builder: (context, _) => MaterialApp(
          title: '梦境档案员',
          debugShowCheckedModeBanner: false,
          key: ObjectKey(current),
          scaffoldMessengerKey: current.isDemo ? _demoMessages : _messages,
          theme: DreamTheme.build(),
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) {
            // 文字缩放上限保证布局不溢出
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(
                disableAnimations:
                    mq.disableAnimations || current.state.reduceMotion,
                textScaler: mq.textScaler.clamp(
                  minScaleFactor: 0.9,
                  maxScaleFactor: 1.3,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Column(
                    children: [
                      if (current.isDemo)
                        Material(
                          color: const Color(0xFFFFE9CA),
                          child: SafeArea(
                            bottom: false,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 5,
                                horizontal: 8,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.auto_awesome_outlined,
                                    size: 15,
                                    color: DreamColors.gold,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      '林屿  ·  虚拟演示    /    AI 为本地模拟',
                                      style: DreamType.small.copyWith(
                                        color: DreamColors.text,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      Expanded(
                        child: current.isDemo
                            ? MediaQuery.removePadding(
                                context: context,
                                removeTop: true,
                                child: Builder(
                                  builder: (ctx) => MediaQuery(
                                    data: MediaQuery.of(ctx).copyWith(
                                      disableAnimations:
                                          mq.disableAnimations ||
                                          current.state.reduceMotion,
                                      textScaler: mq.textScaler.clamp(
                                        minScaleFactor: .9,
                                        maxScaleFactor: 1.3,
                                      ),
                                    ),
                                    child: child!,
                                  ),
                                ),
                              )
                            : child ?? const SizedBox.shrink(),
                      ),
                    ],
                  ),
                  if (_busy) ...[
                    const ModalBarrier(
                      dismissible: false,
                      color: Color(0xEEFCF8EF),
                    ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 18),
                          Text(
                            current.isDemo ? '正在切换档案…' : '正在准备档案…',
                            style: DreamType.body.copyWith(
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
          home: AppShell(slf: current),
        ),
      ),
    );
  }
}

/// 初始化服务并启动应用。返回的 AppScope 供测试直接驱动。
Future<AppScope> bootstrap() async {
  final slf = await AppScope.boot();
  runApp(DreamArchiveApp(slf: slf));
  return slf;
}
