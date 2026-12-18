import '../read/knowledge_page.dart';
import '../../data/kb_database.dart';
import '../sculpture.dart';
import '../moon_sea.dart';
import '../library/week_page.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/models.dart';
import '../../core/notices.dart';
import '../../core/theme.dart';
import '../../core/time.dart';
import '../../platform/recorder.dart';
import '../../services/app_scope.dart';
import '../settings/ai_settings_page.dart';
import '../widgets.dart';
import 'draft_flow.dart';
import 'pre_sleep_page.dart';

/// S04 记梦首页：录音放在最容易点到的位置；手输；待处理草稿；睡前打点。
class RecordPage extends StatefulWidget {
  const RecordPage({super.key});

  @override
  State<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends State<RecordPage> with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  late final AppScope slf = AppScope.of(context);
  KbCard? _prompt;
  String? _dayKey;
  Future<void> _daily(String date) async {
    try {
      await KnowledgeBootstrap.forScope(slf).ensureLoaded();
      final rows = await slf.kb.query(
        "SELECT id FROM kb_cards WHERE kind='reflection' AND status='published' ORDER BY id",
      );
      if (rows.isEmpty) return;
      final i =
          DateTime.parse('${date}T00:00:00Z').millisecondsSinceEpoch ~/
          Duration.millisecondsPerDay;
      final card = await slf.kb.card(rows[i % rows.length]['id'] as String);
      if (mounted) {
        setState(() {
          _prompt = card;
          _dayKey = date;
        });
      }
    } catch (_) {
      /* 资料包不可用时仍可记录。 */
    }
  }

  List<Dream> _drafts = const [];
  bool _loading = true;
  String? _provider;
  String? _asrModel;
  bool _busy = false;
  int _today = 0;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addObserver(this);
    slf.queueVersion.addListener(_load);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    slf.queueVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    final key = DreamTime.dateKey(DreamTime.nightOf(DateTime.now()));
    if (_dayKey != key) unawaited(_daily(key));
    final today = await slf.dreams.list(
      readyOnly: true,
      fromDate: key,
      toDate: key,
      limit: -1,
    );
    final rows = await slf.dreams.list(onlyDrafts: true);
    // 当前服务模式（U01 三态提示）
    final provider = await slf.settings.get('service_provider');
    final asrModel = await slf.settings.get('service_asr_model');
    if (!mounted || seq != _loadSeq) return;
    setState(() {
      _today = today.length;
      _drafts = rows;
      _provider = provider;
      _asrModel = asrModel;
      _loading = false;
    });
  }

  Future<void> _startRecording() async {
    if (_busy) return;
    setState(() => _busy = true);
    final navigation = await Navigator.of(context).push<RecordingResult>(
      MaterialPageRoute(builder: (_) => const RecordingPage()),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (navigation == null) return;
    await _load();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReviewPage(
          dreamId: navigation.dreamId,
          manualEntry: navigation.manual,
        ),
      ),
    );
    _load();
  }

  Future<void> _manualWrite() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final id = await slf.dreams.createDraft(
        status: DreamStatus.review,
        wakeMode: 'text',
        transcriptClean: '',
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReviewPage(dreamId: id, manualEntry: true),
        ),
      );
      _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final night = DreamTime.nightOf(now);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            MoonHeader(
              date:
                  '${DreamTime.dateFromKey(DreamTime.dateKey(night))}  ·  ${DreamTime.weekday(night)}',
              record: _busy ? null : _startRecording,
              write: _busy ? null : _manualWrite,
              onNight: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      PreSleepPage(initialDate: DreamTime.dateKey(night)),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 8),
                  DCard(
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const WeekPage()),
                      );
                      _load();
                    },
                    child: Row(
                      children: [
                        const Icon(
                          Icons.bar_chart_rounded,
                          color: DreamColors.gold,
                          size: 30,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('七夜回顾', style: DreamType.section),
                              Text(
                                _loading
                                    ? '正在读取梦库'
                                    : _today > 0
                                    ? '今天已归档 $_today 场梦'
                                    : '回看原梦、情绪和白天经历',
                                style: DreamType.small,
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right,
                          color: DreamColors.textDim,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (!_loading) _modeStrip(),
                  if (_prompt != null && _drafts.isEmpty) ...[
                    const SizedBox(height: 18),
                    DCard(
                      color: DreamColors.night,
                      border: DreamColors.hairline,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              KnowledgeCardPage(cardId: _prompt!.id),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.auto_awesome_outlined,
                                color: DreamColors.moon,
                                size: 17,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '每日一问  ·  ${_prompt!.conceptName ?? "回忆练习"}',
                                  style: DreamType.small.copyWith(
                                    color: DreamColors.moon,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.north_east,
                                size: 16,
                                color: DreamColors.textDim,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(_prompt!.title, style: DreamType.body),
                          const SizedBox(height: 4),
                          Text(
                            _prompt!.statement,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: DreamType.small,
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_drafts.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    SectionTitle(
                      '待处理草稿',
                      trailing: Text(
                        '${_drafts.length}',
                        style: DreamType.small,
                      ),
                    ),
                  ],
                  ..._drafts.map(
                    (d) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _DraftTile(
                        dream: d,
                        onOpen: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ReviewPage(dreamId: d.id),
                            ),
                          );
                          _load();
                        },
                        onRetry: () async {
                          final r = await slf.jobs.retry(d.id);
                          _load();
                          if (!context.mounted) return;
                          Crumbs.show(
                            context,
                            r.message ?? '已重试',
                            error: !r.ok,
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 三态提示：真实试用 / 自接服务 / 示例演练。
  ///
  /// 文档要求“记梦首页让用户一眼看见真实试用、自接服务与示例演练的状态，
  /// 录音结束优先展示已保存到本机”。这里只显示状态，不打断录音流程。
  Widget _modeStrip() {
    final provider = _provider;
    final String label;
    final String detail;
    final Color color;
    final IconData icon;
    if (provider == 'none') {
      label = '仅本机';
      detail = '录音和文字保存在本机，转写已关闭';
      color = DreamColors.textDim;
      icon = Icons.lock_outline;
    } else if (provider == 'experience') {
      label = '开发者免费体验';
      detail = '无需密钥 · 授权后可转写和解梦 · 点此查额度或自接 API';
      color = DreamColors.moon;
      icon = Icons.cloud_done_outlined;
    } else if (provider == null || provider == 'mock') {
      label = slf.isDemo ? '本地模拟' : '仅本机';
      detail = slf.isDemo ? '录音可回听，转写展示固定示例文稿' : '已保存的录音可回听，配置语音服务后可转写';
      color = DreamColors.warning;
      icon = Icons.science_outlined;
    } else {
      final hasAsr = (_asrModel ?? '').isNotEmpty;
      label = hasAsr ? '自接服务' : '自接服务（仅文本）';
      detail = hasAsr ? '录音会发送到你配置的服务做转写' : '未配置语音转写模型，录音只能保存在本机';
      color = hasAsr ? DreamColors.moon : DreamColors.warning;
      icon = hasAsr ? Icons.cloud_done_outlined : Icons.cloud_off_outlined;
    }
    return DCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () async {
        await Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => AiSettingsPage(slf: slf)));
        _load();
      },
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: DreamType.body.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(detail, style: DreamType.small),
              ],
            ),
          ),
          Text('设置', style: DreamType.small.copyWith(color: DreamColors.moon)),
        ],
      ),
    );
  }
}

class _DraftTile extends StatelessWidget {
  const _DraftTile({
    required this.dream,
    required this.onOpen,
    required this.onRetry,
  });
  final Dream dream;
  final VoidCallback onOpen;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final job = DreamJob.tryParse(dream.jobJson);
    final reason = switch (job?.pausedReason) {
      'unauthorized' => '等待授权',
      'key_invalid' => '密钥无效',
      'quota' => '额度不足',
      'error' => '服务错误',
      _ => null,
    };
    final preview = dream.text.isEmpty
        ? (dream.audioPath != null ? '录音已保存在本机' : '空白手写记录')
        : dream.text;
    return DCard(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusChip(dream.status, reason: reason),
              const Spacer(),
              Text(
                DreamTime.friendly(DreamTime.parseOrNow(dream.recordedAt)),
                style: DreamType.small.copyWith(fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            preview,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: DreamType.body.copyWith(height: 1.6),
          ),
          if (dream.audioPath != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.graphic_eq, size: 14, color: DreamColors.moon),
                const SizedBox(width: 4),
                Text(
                  '录音 ${DreamTime.mmssFromMs(dream.audioDurationMs)}',
                  style: DreamType.small.copyWith(fontSize: 12),
                ),
                const Spacer(),
                TextButton(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(minimumSize: const Size(48, 36)),
                  child: const Text('重试'),
                ),
                TextButton(
                  onPressed: onOpen,
                  style: TextButton.styleFrom(minimumSize: const Size(48, 36)),
                  child: const Text('继续'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// S05 录音：计时、暂停、重录、结束。
class RecordingPage extends StatefulWidget {
  const RecordingPage({super.key, this.existingDraftId});
  final int? existingDraftId;

  @override
  State<RecordingPage> createState() => _RecordingPageState();
}

class _RecordingPageState extends State<RecordingPage> {
  late final AppScope slf = AppScope.of(context);
  RecorderService get rec => slf.recorder;
  StreamSubscription<Duration>? _ticks;
  StreamSubscription<double>? _levels;
  final _history = List<double>.filled(28, 0, growable: true);
  bool _starting = true;

  bool _openingText = false;
  Future<void> _startManualDraft() async {
    if (_openingText) return;
    _openingText = true;
    try {
      await rec.cancel();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final id = await slf.dreams.createDraft(
        status: DreamStatus.review,
        wakeMode: 'text',
        transcriptClean: '',
      );
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(RecordingResult(dreamId: id, manual: true));
      }
    } catch (_) {
      if (mounted) Crumbs.show(context, '未能建立草稿，请检查储存空间后重试', error: true);
    } finally {
      _openingText = false;
    }
  }

  String? _error;
  bool _finalizing = false;
  Duration _elapsed = Duration.zero;
  bool _experience = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    _starting = true;
    await _ticks?.cancel();
    await _levels?.cancel();
    if (!mounted) return;
    final ({bool ok, String? error}) r;
    try {
      r = await rec.start();
    } catch (_) {
      if (mounted) {
        setState(() {
          _starting = false;
          _error = 'start';
        });
      }
      return;
    }
    if (!mounted) {
      if (r.ok) await rec.cancel();
      return;
    }
    setState(() => _starting = false);
    if (!r.ok) {
      setState(() => _error = r.error);
      return;
    }
    slf.jobs.config().then((cfg) {
      if (mounted) setState(() => _experience = cfg.isExperience);
    });
    _history.fillRange(0, 28, 0);
    _levels = rec.levels().listen((amplitude) {
      if (!mounted || rec.phase != RecorderPhase.recording) return;
      setState(() {
        _history.removeAt(0);
        _history.add(amplitude);
      });
    }, onError: (_) {});
    _ticks = rec.elapsed.listen((d) {
      if (mounted) setState(() => _elapsed = d);
    });
  }

  Future<void> _finish() async {
    try {
      await _finishRecording();
    } catch (_) {
      if (mounted) {
        setState(() {
          _finalizing = false;
          _error = 'stop';
        });
      }
    }
  }

  Future<void> _finishRecording() async {
    if (_finalizing) return;
    setState(() => _finalizing = true);
    await _levels?.cancel();
    await _ticks?.cancel();
    final outcome = await rec.stop();
    if (!mounted) return;
    if (outcome == null) {
      setState(() {
        _finalizing = false;
        _error = 'stop';
      });
      return;
    }
    // 先把完整文件移入应用私有目录，再关联本地草稿
    final existing = widget.existingDraftId == null
        ? null
        : await slf.dreams.byId(widget.existingDraftId!);
    final id = await slf.dreams.createRecordingDraft(
      audioPath: slf.storage.relative(outcome.absolutePath),
      durationMs: outcome.durationMs,
      replace: existing,
    );
    if (outcome.tooShort) {
      // E02：录音太短
      if (!mounted) return;
      setState(() => _finalizing = false);
      final again = await _showNoticeDialog(DreamNotice.e02, '重新录', '手动写');
      if (!mounted) return;
      if (again == 1) {
        setState(() {
          _error = null;
          _elapsed = Duration.zero;
        });
        _start();
      } else {
        Navigator.of(context).pop(RecordingResult(dreamId: id));
      }
      return;
    }
    // 记录就绪后立即尝试转写（未授权时保持本地草稿，不出站）。
    unawaited(slf.jobs.advance(id));
    if (!mounted) return;
    Navigator.of(context).pop(RecordingResult(dreamId: id));
  }

  Future<int> _showNoticeDialog(DreamNotice notice, String a, String b) async {
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(notice.title),
        content: notice.body.isEmpty ? null : Text(notice.body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 0),
            child: const Text('取消'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx, 2), child: Text(b)),
          FilledButton(onPressed: () => Navigator.pop(ctx, 1), child: Text(a)),
        ],
      ),
    );
    return v ?? 0;
  }

  @override
  void dispose() {
    _ticks?.cancel();
    _levels?.cancel();
    if (!_finalizing && rec.phase != RecorderPhase.idle) {
      unawaited(rec.cancel());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error == 'start' || _error == 'stop') {
      return Scaffold(
        appBar: StudioBar(Relic.sail, title: const Text('录音')),
        body: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            children: [
              Text(
                _error == 'start'
                    ? '无法启动录音，请检查麦克风是否被其他应用占用。'
                    : '未能确认录音已保存。请检查可用空间并返回梦库查看草稿。',
                style: DreamType.body,
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('返回记梦'),
              ),
              OutlinedButton(
                onPressed: _startManualDraft,
                child: const Text('手动写'),
              ),
            ],
          ),
        ),
      );
    }
    if (_error != null) {
      final notice = _error == 'permission'
          ? DreamNotice.e01
          : _error == 'space'
          ? DreamNotice.e03
          : DreamNotice.e01;
      return Scaffold(
        appBar: StudioBar(Relic.sail, title: const Text('录音')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              NoticeView(
                notice: notice,
                onPrimary: () async {
                  if (_error == 'permission') {
                    await openAppSettings();
                  }
                  if (context.mounted) Navigator.of(context).pop();
                },
                onSecondary: _startManualDraft,
              ),
              const Spacer(),
            ],
          ),
        ),
      );
    }
    final phase = rec.phase;
    if (_starting || _finalizing) {
      return PopScope(
        canPop: false,
        child: Scaffold(
          appBar: StudioBar(
            Relic.sail,
            title: Text(_finalizing ? '正在保存' : '准备录音'),
            automaticallyImplyLeading: false,
          ),
          body: const Center(child: CircularProgressIndicator()),
        ),
      );
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && !_finalizing) await _finish();
      },
      child: Scaffold(
        appBar: StudioBar(
          Relic.sail,
          title: const Text('录音'),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () async {
              await rec.cancel();
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                const Spacer(),
                _Waveform(levels: _history),
                const SizedBox(height: 28),
                Semantics(
                  liveRegion: true,
                  label: '已录音 ${DreamTime.clock(_elapsed)}',
                  child: Text(
                    DreamTime.clock(_elapsed),
                    style: DreamType.pageTitle.copyWith(
                      fontSize: 52,
                      fontWeight: FontWeight.w300,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _experience && _elapsed.inSeconds >= 90
                      ? '超过体验时长，仍可保存在本机'
                      : phase == RecorderPhase.paused
                      ? '已暂停'
                      : _experience
                      ? '正在录音 · 免费转写每段最多 90 秒'
                      : '正在录音，说慢一点也可以',
                  style: DreamType.small,
                ),
                const Spacer(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _RoundAction(
                      icon: Icons.close,
                      label: '重录',
                      onTap: () async {
                        await rec.cancel();
                        if (!mounted) return;
                        setState(() {
                          _starting = true;
                          _elapsed = Duration.zero;
                        });
                        _start();
                      },
                    ),
                    _MainAction(
                      paused: phase == RecorderPhase.paused,
                      onTap: () async {
                        if (phase == RecorderPhase.recording) {
                          await rec.pause();
                        } else {
                          await rec.resume();
                        }
                        setState(() {});
                      },
                    ),
                    _RoundAction(
                      icon: Icons.stop_rounded,
                      label: '结束',
                      highlight: true,
                      onTap: _finalizing ? null : _finish,
                    ),
                  ],
                ),
                const SizedBox(height: 40),
                Text(
                  '结束后会先保存为本机草稿，再按你的授权进行转写。',
                  style: DreamType.small.copyWith(fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RecordingResult {
  RecordingResult({required this.dreamId, this.manual = false});
  final bool manual;
  final int dreamId;
}

class _MainAction extends StatelessWidget {
  const _MainAction({required this.paused, required this.onTap});
  final bool paused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: paused ? '继续录音' : '暂停录音',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 76,
          height: 76,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: DreamColors.raised,
            border: Border.fromBorderSide(
              BorderSide(color: Color(0x33A7A9C7), width: 2),
            ),
          ),
          child: Icon(
            paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
            size: 36,
            color: DreamColors.text,
          ),
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.label,
    this.onTap,
    this.highlight = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: label,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: highlight ? DreamColors.dream : DreamColors.card,
              ),
              child: Icon(
                icon,
                size: 28,
                color: highlight ? const Color(0xFF0B0D1E) : DreamColors.text,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, style: DreamType.small.copyWith(fontSize: 12)),
      ],
    );
  }
}

class _Waveform extends StatelessWidget {
  const _Waveform({required this.levels});
  final List<double> levels;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 72,
    child: MediaQuery.disableAnimationsOf(context)
        ? const Center(
            child: Icon(Icons.mic_rounded, size: 44, color: DreamColors.gold),
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final level in levels)
                Flexible(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    width: 4,
                    height: 5 + level * 62,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      color: Color.lerp(
                        DreamColors.moon,
                        DreamColors.gold,
                        level,
                      ),
                    ),
                  ),
                ),
            ],
          ),
  );
}
