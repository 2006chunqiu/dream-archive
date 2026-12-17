import 'package:flutter/services.dart' show rootBundle;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../ai/demo_client.dart';
import '../ai/redaction.dart';

import '../ai/client.dart';
import '../ai/evidence.dart';
import '../ai/observation_service.dart';
import '../core/events.dart';
import '../core/models.dart';
import '../data/db.dart';
import '../data/dream_repository.dart';
import '../data/kb_database.dart';
import '../data/misc_repository.dart';
import '../data/samples.dart';
import '../data/settings_repository.dart';
import '../data/symbol_repository.dart';
import '../platform/credentials.dart';
import '../platform/recorder.dart';
import '../platform/storage.dart';
import 'job_runner.dart';

/// 服务定位器：页面只发出操作，异步任务由服务层管理（§八）。
class AppScope {
  AppScope._({
    required this.isDemo,
    required this.db,
    required this.kb,
    required this.storage,
    required this.settings,
    required this.dreams,
    required this.symbols,
    required this.misc,
    required this.samples,
    required this.credentials,
    required this.client,
    required this.jobs,
    required this.evidence,
    required this.observations,
    required this.recorder,
    required this.events,
    required this.state,
  });

  final bool isDemo;
  final DreamDb db;
  static AppScope of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ArchiveHost>()?.scope ?? I;

  /// 公共知识库（独立文件，可整包替换）。
  final KbDatabase kb;
  final AppStorage storage;
  final SettingsRepository settings;
  final DreamRepository dreams;
  final SymbolRepository symbols;
  final MiscRepository misc;
  final SampleLibrary samples;
  final CredentialStore credentials;
  final AiClient client;
  final JobRunner jobs;
  final EvidenceService evidence;
  final ObservationService observations;
  final RecorderService recorder;
  final AppEvents events;
  final AppState state;

  /// 队列变化计数：任务写入后通知界面刷新。
  final ValueNotifier<int> queueVersion = ValueNotifier(0);

  static AppScope? _instance;
  static AppScope get I {
    final i = _instance;
    if (i == null) throw StateError('AppScope 尚未初始化');
    return i;
  }

  static Future<AppScope> boot({
    AppStorage? localStorage,
    bool demo = false,
  }) async {
    final storage = demo
        ? await AppStorage.at(
            await Directory.systemTemp.createTemp('dream_demo_'),
          )
        : (localStorage ?? await AppStorage.open());
    await storage.ensure();
    final db = demo
        ? await DreamDb.openMemory()
        : await DreamDb.open(storage.dbPath);
    // 知识库独立打开；首次为空，等快照导入后才可检索。
    final kb = demo
        ? await KbDatabase.openMemory()
        : await KbDatabase.open(storage.kbPath);
    // 持久清理清单：启动时补偿删除失败的文件
    final settings = SettingsRepository(db);
    final dreams = DreamRepository(
      db,
      resolveFile: (path) async => File(storage.absolute(path)),
    );
    final symbols = SymbolRepository(db, dreams);
    final misc = MiscRepository(db);
    final samples = SampleLibrary(dreams, settings);
    final credentials = demo ? CredentialStore.temporary() : CredentialStore();
    if (!demo && !await settings.getBool('experience_default_v1')) {
      await settings.installExperienceDefault(
        hasOwnKeys:
            (await credentials.read(CredentialStore.apiKeyKey) ?? '')
                .isNotEmpty ||
            (await credentials.read(CredentialStore.asrKeyKey) ?? '')
                .isNotEmpty,
      );
    }
    final events = AppEvents();
    final client = demo
        ? DemoClient()
        : AiClient(
            authorize: settings.allows,
            protect: (text) async => Redactor.apply(
              text,
              knownPeople: [
                for (final p in await symbols.people())
                  if (p.displayName case final String name) name,
              ],
            ).text,
            onCall:
                ({
                  required String feature,
                  required String? model,
                  required int durationMs,
                  required String status,
                  String? errorCode,
                }) {
                  // 只记录技术元数据；原始响应与原文不进日志。
                  unawaited(
                    settings.recordAiCall(
                      feature: feature,
                      provider: 'adapter',
                      model: model,
                      durationMs: durationMs,
                      status: status,
                      errorCode: errorCode,
                    ),
                  );
                },
          );
    final recorder = RecorderService();
    await recorder.attach(storage);
    final state = AppState(
      dreams: dreams,
      settings: settings,
      symbols: symbols,
      misc: misc,
      events: events,
    );
    state.reduceMotion = await settings.getBool('reduce_motion');
    final jobs = JobRunner(
      dreams: dreams,
      settings: settings,
      client: client,
      credentials: credentials,
      storage: storage,
      events: events,
    );
    final evidence = EvidenceService(db, symbols);
    final observations = ObservationService(client);
    final scope = AppScope._(
      isDemo: demo,
      db: db,
      kb: kb,
      storage: storage,
      settings: settings,
      dreams: dreams,
      symbols: symbols,
      misc: misc,
      samples: samples,
      credentials: credentials,
      client: client,
      jobs: jobs,
      evidence: evidence,
      observations: observations,
      recorder: recorder,
      events: events,
      state: state,
    );
    scope.jobs.changed.listen((id) {
      scope.queueVersion.value++;
      state.notifyQueue();
    });
    // 演示账号只由自己的组件树访问，永远不替换主档案单例。
    if (demo) {
      return scope;
    }
    _instance = scope;
    // 启动扫描临时目录：有效片段恢复为草稿（§六 状态与重试）
    await dreams.drainCleanupQueue(storage.absolute);
    await _recover(storage, dreams);
    unawaited(jobs.resumePending());
    return scope;
  }

  static Future<void> _recover(
    AppStorage storage,
    DreamRepository dreams,
  ) async {
    final recovered = await storage.scanRecoverable();
    for (final rel in recovered) {
      final known = await dreams.db.query(
        "SELECT 1 FROM dreams WHERE audio_path=? UNION SELECT 1 FROM app_settings WHERE key=?",
        [rel, 'pending_cleanup_$rel'],
      );
      if (known.isNotEmpty) continue;
      await dreams.createDraft(
        audioPath: rel,
        status: DreamStatus.localDraft,
        wakeMode: 'voice',
      );
    }
    if (recovered.isNotEmpty) storage.clearRecovered();
  }

  /// 待处理草稿数量（S04 展示）
  Future<int> pendingDraftCount() async {
    final rows = await db.query(
      "SELECT count(*) AS n FROM dreams WHERE is_sample = 0 AND status <> 'ready'",
    );
    return (rows.first['n'] as num).toInt();
  }

  /// 当前配置与密钥
  Future<(ServiceConfig, String?)> configAndKey() async {
    return db.transaction(
      () async => (await jobs.config(), await jobs.apiKey()),
    );
  }

  /// 转写用的配置与 Key（语音可能与文本是不同的服务商）。
  Future<(ServiceConfig, String?)> configAndAsrKey() async {
    return jobs.asrConfigAndKey();
  }

  /// 三段合成朗读只会写入本次会话目录，数据库从不引用主账号路径。
  Future<void> installDemoAudio() async {
    if (!isDemo) throw StateError('演示朗读只供虚拟档案使用');
    final rows = await db.query(
      "SELECT id FROM dreams WHERE status='ready' ORDER BY id LIMIT 3",
    );
    const durations = [15360, 12330, 11990];
    for (int i = 0; i < rows.length; i++) {
      final bytes = await rootBundle.load('assets/demo/linyu_$i.m4a');
      final relative = 'recordings/linyu_$i.m4a';
      await File(storage.absolute(relative)).writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      await db.run(
        "UPDATE dreams SET audio_path=?,audio_duration_ms=?,wake_mode='voice' WHERE id=?",
        [relative, durations[i], rows[i]['id']],
      );
    }
  }

  Future<void> closeDemo() async {
    if (!isDemo) {
      throw StateError('仅允许关闭演示账号');
    }
    dispose();
    await recorder.dispose();
    await credentials.deleteAll();
    await kb.close();
    await db.close();
    // 目录只可能由本次 createTemp 生成，无用户可修改路径。
    final temp = storage.root;
    if (temp.parent.path == Directory.systemTemp.path &&
        temp.uri.pathSegments
            .where((e) => e.isNotEmpty)
            .last
            .startsWith('dream_demo_') &&
        await temp.exists()) {
      await temp.delete(recursive: true);
    }
  }

  void dispose() {
    jobs.dispose();
    state.dispose();
    queueVersion.dispose();
  }
}

/// 轻量应用级状态（当前标签、时间线/日历视图、示例展示模式）。
class AppState extends ChangeNotifier {
  AppState({
    required this.dreams,
    required this.settings,
    required this.symbols,
    required this.misc,
    required this.events,
  });

  final DreamRepository dreams;
  final SettingsRepository settings;
  final SymbolRepository symbols;
  final MiscRepository misc;
  final AppEvents events;

  /// 队列变化计数（界面监听刷新）。
  final ValueNotifier<int> _queueVersion = ValueNotifier(0);
  ValueListenable<int> get queueVersion => _queueVersion;
  void notifyQueue() => _queueVersion.value++;

  bool reduceMotion = false;
  Future<void> setMotion(bool reduced) async {
    reduceMotion = reduced;
    notifyListeners();
    await settings.setBool('reduce_motion', reduced);
  }

  int tabIndex = 0;
  bool libraryCalendar = false;
  bool sampleMode = false;

  void setTab(int i) {
    if (tabIndex == i) return;
    tabIndex = i;
    notifyListeners();
  }

  void setLibraryCalendar(bool v) {
    libraryCalendar = v;
    notifyListeners();
  }

  void setSampleMode(bool v) {
    sampleMode = v;
    notifyListeners();
  }

  @override
  void dispose() {
    _queueVersion.dispose();
    super.dispose();
  }
}

class ArchiveHost extends InheritedWidget {
  const ArchiveHost({
    super.key,
    required this.scope,
    required this.toggle,
    required super.child,
  });
  final AppScope scope;
  final Future<void> Function() toggle;
  static ArchiveHost? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ArchiveHost>();
  @override
  bool updateShouldNotify(ArchiveHost oldWidget) => scope != oldWidget.scope;
}
