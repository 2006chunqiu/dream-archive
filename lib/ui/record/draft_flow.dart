import '../sculpture.dart';
import '../../data/motif_words.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../../ai/errors.dart';
import '../../core/models.dart';
import '../../core/notices.dart';
import '../../core/theme.dart';
import '../../core/time.dart';
import '../../services/app_scope.dart';
import '../settings/ai_settings_page.dart';
import '../widgets.dart';
import 'record_page.dart' show RecordingPage, RecordingResult;
import 'recovery.dart';

/// 授权卡片：分阶段授权、绑定服务设置、可撤销。
Future<bool> ensureConsent(BuildContext context, String scope) async {
  final slf = AppScope.of(context);
  if (slf.isDemo && (scope == 'text' || scope == 'asr')) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('本地模拟'),
        content: Text(
          scope == 'asr'
              ? '演示将填入一段固定文稿，与实际录音内容无关。录音只留在本次演示中。'
              : '本次使用本地规则整理，不连接任何模型。你可以继续校对。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('继续演示'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await slf.settings.grant(scope);
    }
    return ok == true;
  }
  if (await slf.settings.consented(scope)) return true;
  final (cfg, key) = scope == 'asr'
      ? await slf.configAndAsrKey()
      : await slf.configAndKey();
  final titles = {
    'asr': ('授权音频转写', '麦克风录下的整段音频会发送到 ${cfg.label} 做语音识别。'),
    'text': ('授权文本处理', '你选择的文本会发给 ${cfg.label} 整理、分类或续写。首次整理可能含姓名和地点。'),
    'image': ('授权配图生成', '通过复核的画面描述会发送到服务生成配图。'),
    'background': ('允许自动续跑', '应用打开时自动重试，重新打开后恢复排队的任务。'),
  };
  final t = titles[scope] ?? ('授权', '发送必要内容到所选服务。');
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(t.$1),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.$2),
          const SizedBox(height: 10),
          Text(
            cfg.isExperience
                ? '免费体验通过开发者网关转交${scope == 'asr' ? '硅基流动，每段最多 90 秒、1 MiB' : 'DeepSeek'}。每次转发使用 1 次对应额度。网关用安装标识和网络地址的摘要计数。'
                : '服务：${cfg.label} · ${scope == 'asr' ? cfg.effectiveAsrBaseUrl : cfg.baseUrl}  密钥：${key == null ? '未填写' : '已配置'}',
            style: DreamType.small,
          ),
          const SizedBox(height: 6),
          const Text(
            '音频可能包含说出口的姓名等信息。你可以随时在“我的 → AI 设置”撤销授权。',
            style: TextStyle(
              fontSize: 13,
              color: DreamColors.textDim,
              height: 1.5,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('暂不授权'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('同意'),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  final fresh = await slf.jobs.config();
  if (fresh.provider != cfg.provider ||
      fresh.baseUrl != cfg.baseUrl ||
      fresh.effectiveAsrBaseUrl != cfg.effectiveAsrBaseUrl)
    return false;
  await slf.settings.grant(scope);
  return true;
}

/// S06 转写校对 + S07 结构化确认（同一流程的两段）
class ReviewPage extends StatefulWidget {
  const ReviewPage({
    super.key,
    required this.dreamId,
    this.manualEntry = false,
  });
  final int dreamId;
  final bool manualEntry;

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  late final AppScope slf = AppScope.of(context);
  final _textCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _summaryCtrl = TextEditingController();
  final _audio = AudioPlayer();

  Dream? _dream;
  DreamProposal _proposal = DreamProposal();
  List<DreamSymbolLink> _symbols = const [];
  List<PersonLink> _people = const [];
  Mood? _mood;
  int _intensity = 3;
  bool _changed = false;
  bool _detailsChanged = false;
  bool _saving = false;
  bool _loading = true;
  bool _playing = false;
  StreamSubscription<PlayerState>? _playerEvents;
  String? _taskLabel;
  String? _noticeCode;
  bool _failedAudio = false;
  final _manualFocus = FocusNode();
  bool _working = false;
  String? _seenJob;
  Timer? _poll;

  /// 30 秒体验的关键计时：进入可校对界面即可停止。
  bool _exitDialog = false;

  @override
  void initState() {
    super.initState();

    _load();
    _poll = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _load(silent: true),
    );
  }

  @override
  void dispose() {
    _manualFocus.dispose();
    _poll?.cancel();
    _textCtrl.dispose();
    _titleCtrl.dispose();
    _summaryCtrl.dispose();
    _playerEvents?.cancel();
    _audio.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false, String? submittedText}) async {
    final d = await slf.dreams.byId(widget.dreamId);
    if (!mounted) return;
    if (d == null) {
      Navigator.of(context).pop();
      return;
    }
    final symbols = await slf.symbols.symbolsOfDream(d.id);
    final people = await slf.symbols.peopleOfDream(d.id);
    if (!mounted) return;
    setState(() {
      final first = _dream == null;
      _dream = d;
      if (first || !_changed) {
        _textCtrl.text = d.transcriptClean ?? d.transcriptRaw ?? '';
      }
      if (first ||
          !_changed ||
          (!_detailsChanged &&
              submittedText != null &&
              _textCtrl.text.trim() == submittedText &&
              d.text == submittedText)) {
        _proposal = DreamProposal.fromJsonString(d.proposalJson);
        _titleCtrl.text = _proposal.title ?? d.title ?? '';
        _summaryCtrl.text = _proposal.summary ?? d.summary ?? '';
        _mood = Mood.fromCode(_proposal.mood ?? d.mood);
        _intensity = _proposal.moodIntensity ?? d.moodIntensity ?? 3;
      }
      if (symbols.isNotEmpty) _symbols = symbols;
      if (people.isNotEmpty) _people = people;
      final current = DreamJob.tryParse(d.jobJson);
      if (d.jobJson != _seenJob) {
        _seenJob = d.jobJson;
        final failure = current?.lastError;
        if (current != null &&
            failure != null &&
            failure.startsWith('E') &&
            current.pausedReason != 'manual_pause') {
          _failedAudio = current.stage == 'asr';
          _noticeCode = failure;
        } else if (current == null || failure == null) {
          _noticeCode = null;
        }
      }
      _taskLabel = _runningLabel(d);
      _loading = false;
    });
  }

  String? _runningLabel(Dream d) {
    if (slf.jobs.isRunning(d.id)) {
      return switch (d.status) {
        DreamStatus.pendingAsr => '正在转写录音',
        DreamStatus.pendingAi => '正在整理成结构化草稿',
        _ => '正在处理',
      };
    }
    return null;
  }

  bool get _needsTranscribe =>
      (_dream?.audioPath?.isNotEmpty ?? false) &&
      (_textCtrl.text.trim().isEmpty);

  Future<void> _transcribe() async {
    if (_working || slf.jobs.isRunning(widget.dreamId)) return;
    final original = _textCtrl.text;
    if (original.trim().isNotEmpty) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('重新转写这段录音？'),
          content: const Text('转写成功后替换当前文字。失败时仍保留当前内容。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('保留原文'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('重新转写'),
            ),
          ],
        ),
      );
      if (!mounted || replace != true) return;
    }
    if (!await ensureConsent(context, 'asr') || !mounted) return;
    setState(() {
      _working = true;
      _taskLabel = '正在转写录音';
      _noticeCode = null;
    });
    try {
      final r = await slf.jobs.advance(
        widget.dreamId,
        manual: true,
        transcribe: true,
      );
      if (!mounted) return;
      if (r.ok && _textCtrl.text == original) {
        final updated = await slf.dreams.byId(widget.dreamId);
        if (!mounted) return;
        if (_textCtrl.text == original && updated != null)
          _textCtrl.text = updated.text;
      }
      setState(() {
        _failedAudio = true;
        _noticeCode = r.ok ? null : r.message;
      });
      await _load();
    } finally {
      if (mounted)
        setState(() {
          _working = false;
          _taskLabel = null;
        });
    }
  }

  Future<void> _extract() async {
    if (_working || slf.jobs.isRunning(widget.dreamId)) return;
    if (_textCtrl.text.trim().isEmpty) {
      _manualFocus.requestFocus();
      return;
    }
    if (!await ensureConsent(context, 'text')) {
      _showNotice(DreamNotice.e07);
      return;
    }
    if (!mounted) return;
    _failedAudio = false;
    final submittedText = _textCtrl.text.trim();
    final r = await slf.jobs.advance(
      widget.dreamId,
      manual: true,
      overrideText: submittedText,
    );
    if (!mounted) return;
    setState(() => _noticeCode = r.ok ? null : r.message);
    await _load(submittedText: r.ok ? submittedText : null);
  }

  void _showNotice(DreamNotice n) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: NoticeView(
          notice: n,
          onPrimary: () => Navigator.pop(ctx),
          onSecondary: () => Navigator.pop(ctx),
        ),
      ),
    );
  }

  Future<void> _save() async {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) {
      _showNotice(DreamNotice.e05);
      return;
    }
    setState(() => _saving = true);
    final symbols =
        (_symbols.isEmpty
                ? _proposal.symbols
                : _symbols.map(
                    (s) => ProposedSymbol(
                      name: s.name,
                      kind: s.kind,
                      quote: s.evidenceQuote,
                    ),
                  ))
            .map(
              (s) => ProposedSymbol(
                name: s.name,
                kind: s.kind,
                quote: s.quote != null && text.contains(s.quote!)
                    ? s.quote
                    : null,
              ),
            )
            .toList();
    final proposal = DreamProposal(
      title: _titleCtrl.text.trim().isEmpty ? null : _titleCtrl.text.trim(),
      summary: _summaryCtrl.text.trim().isEmpty
          ? null
          : _summaryCtrl.text.trim(),
      mood: _mood?.code,
      moodIntensity: _mood == null ? null : _intensity,
      symbols: symbols,
      people: _proposal.people,
      isInterrupted: _proposal.isInterrupted,
      validated: true,
      warnings: _proposal.warnings,
    );
    // 手动写梦时还没有草稿行（dreamId 为占位值），必须先建一条再确认入库，
    // 否则 updateTranscript / confirm 会作用在不存在的记录上，静默失败。
    var id = widget.dreamId;
    if (id <= 0) {
      id = await slf.dreams.createDraft(
        transcriptRaw: text,
        transcriptClean: text,
        status: DreamStatus.pendingAi,
        wakeMode: 'text',
      );
    }
    try {
      await slf.dreams.updateTranscript(id, text);
      await slf.dreams.confirm(id: id, proposal: proposal);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        Crumbs.show(context, '未能归档，请保留当前页面并重试', error: true);
      }
      return;
    }
    slf.queueVersion.value++;
    if (!mounted) return;
    setState(() {
      _saving = false;
      _changed = false;
    });
    Crumbs.show(context, '已保存');
    Navigator.of(context).pop();
  }

  Future<void> _togglePlay() async {
    final path = _dream?.audioPath;
    if (path == null) return;
    if (_playing) {
      await _audio.pause();
      setState(() => _playing = false);
      return;
    }
    try {
      await _audio.setFilePath(slf.storage.absolute(path));
      if (!mounted) return;
      setState(() => _playing = true);
      _playerEvents ??= _audio.playerStateStream.listen((s) {
        if (s.processingState == ProcessingState.completed && mounted) {
          setState(() => _playing = false);
        }
      });
      await _audio.play();
    } catch (_) {
      if (!mounted) return;
      setState(() => _playing = false);
      Crumbs.show(context, '无法播放录音文件', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _dream;
    if (_loading || d == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final isReady = d.status == DreamStatus.ready;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) await _leave();
      },
      child: Scaffold(
        appBar: StudioBar(
          Relic.sail,
          leading: BackButton(onPressed: _leave),
          title: Text(
            isReady
                ? '梦境详情'
                : widget.manualEntry
                ? '手写梦境'
                : '转写校对',
          ),
          actions: [
            if (d.isSample)
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: Center(child: DPill('示例', color: DreamColors.moon)),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
          children: [
            Row(
              children: [
                StatusChip(d.status),
                const SizedBox(width: 8),
                Text(
                  DreamTime.friendly(DreamTime.parseOrNow(d.recordedAt)),
                  style: DreamType.small,
                ),
              ],
            ),
            if (_taskLabel != null) ...[
              const SizedBox(height: 12),
              TaskProgress(label: _taskLabel!),
            ],
            if (_noticeCode != null) ...[
              const SizedBox(height: 12),
              _codeNotice(_noticeCode!),
            ],
            if (d.lowConfidenceSpans.isNotEmpty &&
                _textCtrl.text.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              NoticeView(notice: DreamNotice.e06, compact: true),
            ],
            const SizedBox(height: 12),
            if (d.audioPath != null)
              DCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: _togglePlay,
                      icon: Icon(
                        _playing ? Icons.pause_circle : Icons.play_circle,
                      ),
                      color: DreamColors.moon,
                      iconSize: 32,
                      tooltip: '回听录音',
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '回听录音',
                            style: DreamType.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            DreamTime.mmssFromMs(d.audioDurationMs),
                            style: DreamType.small,
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: _transcribe,
                      child: const Text('重新转写'),
                    ),
                  ],
                ),
              ),
            if (_needsTranscribe) ...[
              const SizedBox(height: 12),
              const Text('录音已保存在本机。你可以手动补写，或点「重新转写」。', style: DreamType.small),
            ],
            const SizedBox(height: 16),
            SectionTitle(widget.manualEntry ? '梦境正文' : '校订文本'),
            TextField(
              controller: _textCtrl,
              focusNode: _manualFocus,
              minLines: 6,
              maxLines: null,
              style: DreamType.dreamBody,
              onChanged: (v) {
                setState(() => _changed = true);
              },
              decoration: const InputDecoration(
                hintText: '写下或修改梦的内容。原话会保留下来，方便以后回看。',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.lock_outline,
                  size: 13,
                  color: DreamColors.textDim,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'AI 原始转写${(d.transcriptRaw ?? '').isEmpty ? '：暂无（可用手动输入）' : '：已保留，不被校订覆盖'}',
                    style: DreamType.small.copyWith(fontSize: 12),
                  ),
                ),
                if (!widget.manualEntry)
                  TextButton(
                    onPressed: _extract,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 40),
                    ),
                    child: const Text('重新整理'),
                  ),
              ],
            ),
            if (_proposal.validated || _symbols.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Divider(),
              const SizedBox(height: 16),
              SectionTitle('结构化确认'),
              Row(
                children: [
                  if (isReady)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: Icon(
                        Icons.check_circle,
                        size: 16,
                        color: DreamColors.success,
                      ),
                    ),
                  Expanded(
                    child: Text(
                      isReady ? '已入库，可继续修改字段' : '核对标题、情绪、意象与人物后确认入库。',
                      style: DreamType.small,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _titleCtrl,
                maxLength: 16,
                style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
                decoration: const InputDecoration(
                  labelText: '标题',
                  counterText: '',
                ),
                onChanged: (_) => _markDetailsChanged(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _summaryCtrl,
                maxLines: 2,
                style: DreamType.body,
                decoration: const InputDecoration(labelText: '摘要'),
                onChanged: (_) => _markDetailsChanged(),
              ),
              const SizedBox(height: 16),
              Text('情绪', style: DreamType.label),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in Mood.values)
                    ChoiceChip(
                      label: Text(m.label),
                      selected: _mood == m,
                      onSelected: (_) {
                        setState(() {
                          _mood = _mood == m ? null : m;
                          _markDetailsChanged();
                        });
                      },
                    ),
                ],
              ),
              if (_mood != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text('强度', style: DreamType.label),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Slider(
                        value: _intensity.toDouble(),
                        min: 1,
                        max: 5,
                        divisions: 4,
                        label: '$_intensity',
                        activeColor: DreamColors.dream,
                        onChanged: (v) {
                          setState(() {
                            _intensity = v.round();
                            _markDetailsChanged();
                          });
                        },
                      ),
                    ),
                    Text('$_intensity / 5', style: DreamType.small),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              _SymbolEditor(
                symbols: _symbols.isNotEmpty
                    ? _symbols
                          .map(
                            (s) => ProposedSymbol(
                              name: s.name,
                              kind: s.kind,
                              quote: s.evidenceQuote,
                            ),
                          )
                          .toList()
                    : _proposal.symbols,
                text: _textCtrl.text,
                onChanged: (list) {
                  setState(() {
                    _proposal.symbols = list;
                    _symbols = const [];
                    _markDetailsChanged();
                  });
                },
              ),
              const SizedBox(height: 16),
              _PeopleEditor(
                people: _people.isNotEmpty
                    ? _people
                          .map(
                            (p) => ProposedPerson(
                              alias: p.label,
                              quote: p.persona,
                            ),
                          )
                          .toList()
                    : _proposal.people,
                onChanged: (list) {
                  setState(() {
                    _proposal.people = list;
                    _people = const [];
                    _markDetailsChanged();
                  });
                },
              ),
              if (_proposal.warnings.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: DreamColors.warning.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '整理时发现需要你确认的地方',
                        style: DreamType.small.copyWith(
                          color: DreamColors.warning,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final w in _proposal.warnings)
                        Text(
                          '· $w',
                          style: DreamType.small.copyWith(fontSize: 12),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: () => _openFollowups(d),
                    child: const Text('追问补全'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _extract,
                      child: const Text('重新整理'),
                    ),
                  ),
                ],
              ),
            ] else ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _extract,
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: const Text('用 AI 整理出标题、情绪与意象'),
              ),
              const SizedBox(height: 8),
              Text(
                '整理结果只是草稿，需要你核对后才会入库；不满意可以手动填写。',
                style: DreamType.small.copyWith(fontSize: 12),
              ),
            ],
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: const BoxDecoration(
              color: DreamColors.night,
              border: Border(top: BorderSide(color: DreamColors.hairline)),
            ),
            child: SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check, size: 20),
                label: Text(isReady ? '保存修改' : '确认并保存'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _leave() async {
    if (_saving || _exitDialog) return;
    _exitDialog = true;
    try {
      if (_changed) {
        final choice = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('要保存这次修改吗？'),
            content: const Text('保存后会把这场梦归档。你也可以返回继续编辑。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('放弃修改'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('继续编辑'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('保存'),
              ),
            ],
          ),
        );
        if (!mounted || choice == null) return;
        if (choice) {
          await _save();
          return;
        }
      }
      if (widget.manualEntry) {
        await slf.db.run(
          "DELETE FROM dreams WHERE id=? AND wake_mode='text' AND status='review' AND audio_path IS NULL AND COALESCE(transcript_clean,'')='' AND COALESCE(transcript_raw,'')=''",
          [widget.dreamId],
        );
      }
      if (mounted) Navigator.pop(context);
    } finally {
      _exitDialog = false;
    }
  }

  void _markDetailsChanged() {
    _changed = true;
    _detailsChanged = true;
  }

  Future<void> _rerecord() async {
    if (_playing) await _togglePlay();
    if (!mounted) return;
    final next = await Navigator.push<RecordingResult>(
      context,
      MaterialPageRoute(builder: (_) => const RecordingPage()),
    );
    if (!mounted || next == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ReviewPage(dreamId: next.dreamId, manualEntry: next.manual),
      ),
    );
    if (mounted) Crumbs.show(context, '原录音仍保留在这份草稿中');
  }

  Widget _codeNotice(String code) => RecoveryNotice(
    code: code,
    audio: _failedAudio,
    retryAudio: _transcribe,
    retryText: _extract,
    replay: _togglePlay,
    recordAgain: _rerecord,
    settings: () => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AiSettingsPage(slf: slf)),
    ),
    write: () {
      setState(() => _noticeCode = null);
      _manualFocus.requestFocus();
    },
    cancel: () async {
      setState(() => _noticeCode = null);
      await slf.jobs.pauseRetry(widget.dreamId);
    },
  );

  Future<void> _openFollowups(Dream d) async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => FollowupPage(dreamId: d.id)));
    _load();
  }
}

/// 意象编辑器：可增删、可改名，类别用受控枚举。
class _SymbolEditor extends StatefulWidget {
  const _SymbolEditor({
    required this.symbols,
    required this.text,
    required this.onChanged,
  });
  final List<ProposedSymbol> symbols;
  final String text;
  final ValueChanged<List<ProposedSymbol>> onChanged;

  @override
  State<_SymbolEditor> createState() => _SymbolEditorState();
}

class _SymbolEditorState extends State<_SymbolEditor> {
  late final List<ProposedSymbol> _items = List.of(widget.symbols);

  void _notify() => widget.onChanged(List.of(_items));

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('意象', style: DreamType.label),
            const SizedBox(width: 6),
            Text(
              '${_items.length}',
              style: DreamType.small.copyWith(fontSize: 12),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add, size: 16),
              label: const Text('添加'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 36)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (_items.isEmpty)
          Text('还没有意象。可以从原文里挑几个反复出现的词。', style: DreamType.small),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < _items.length; i++)
              InputChip(
                label: Text(
                  '${_items[i].name} · ${SymbolKind.fromCode(_items[i].kind).label}',
                ),
                onDeleted: () {
                  setState(() => _items.removeAt(i));
                  _notify();
                },
                onPressed: () => _edit(i),
                backgroundColor: DreamColors.raised,
                deleteIconColor: DreamColors.textDim,
                labelStyle: DreamType.small.copyWith(color: DreamColors.text),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (_items.length < 6 &&
            MotifWords.tags(widget.text)
                .any((s) => !_items.any((v) => v.name == s.name))) ...[
          const Text('从原文补充 · 点按添加', style: DreamType.small),
          Wrap(
            spacing: 6,
            children: [
              for (final s in MotifWords.tags(widget.text))
                if (!_items.any((v) => v.name == s.name))
                  ActionChip(
                    label: Text('+ ${s.name}'),
                    onPressed: () {
                      setState(() => _items.add(s));
                      _notify();
                    },
                  ),
            ],
          ),
        ],
        for (final s
            in _items
                .where((s) => s.quote != null && widget.text.contains(s.quote!))
                .take(3))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '「${s.name}」原话：${s.quote}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: DreamType.small.copyWith(
                fontSize: 12,
                color: DreamColors.moon,
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _add() async {
    final name = await _askName();
    if (name == null || name.trim().isEmpty) return;
    setState(
      () => _items.add(
        ProposedSymbol(
          name: name.trim(),
          kind: SymbolKind.object.code,
          quote: _findQuote(name.trim()),
        ),
      ),
    );
    _notify();
  }

  String? _findQuote(String name) {
    final parts = widget.text.split(RegExp(r'[。！？；\n]'));
    for (final p in parts) {
      if (p.contains(name)) return p.trim();
    }
    return null;
  }

  Future<void> _edit(int index) async {
    final current = _items[index];
    String draft = current.name;
    SymbolKind kind = SymbolKind.fromCode(current.kind);
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('编辑意象'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: draft,
                autofocus: true,
                decoration: const InputDecoration(labelText: '名称'),
                onChanged: (v) => draft = v,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<SymbolKind>(
                initialValue: kind,
                items: [
                  for (final k in SymbolKind.values)
                    DropdownMenuItem(value: k, child: Text(k.label)),
                ],
                onChanged: (v) => setLocal(() => kind = v ?? kind),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
    if (result != true) return;
    setState(() {
      _items[index] = ProposedSymbol(
        name: draft.trim().isEmpty ? current.name : draft.trim(),
        kind: kind.code,
        quote: current.quote,
      );
    });
    _notify();
  }

  Future<String?> _askName() async {
    String draft = '';
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加意象'),
        content: TextFormField(
          autofocus: true,
          maxLength: 12,
          decoration: const InputDecoration(hintText: '例如：楼梯、雨、旧楼'),
          onChanged: (v) => draft = v,
          onFieldSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, draft),
            child: const Text('添加'),
          ),
        ],
      ),
    );
  }
}

/// 人物编辑器：默认只用代号，不推断真实身份。
class _PeopleEditor extends StatefulWidget {
  const _PeopleEditor({required this.people, required this.onChanged});
  final List<ProposedPerson> people;
  final ValueChanged<List<ProposedPerson>> onChanged;

  @override
  State<_PeopleEditor> createState() => _PeopleEditorState();
}

class _PeopleEditorState extends State<_PeopleEditor> {
  late final List<ProposedPerson> _items = List.of(widget.people);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('人物', style: DreamType.label),
            const SizedBox(width: 6),
            Text(
              '${_items.length}',
              style: DreamType.small.copyWith(fontSize: 12),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () async {
                String draft = '';
                final v = await showDialog<String>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('添加人物代号'),
                    content: TextFormField(
                      autofocus: true,
                      maxLength: 16,
                      decoration: const InputDecoration(hintText: '例如：同学 A、外婆'),
                      onChanged: (v) => draft = v,
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, draft),
                        child: const Text('添加'),
                      ),
                    ],
                  ),
                );
                if (v == null || v.trim().isEmpty) return;
                setState(() => _items.add(ProposedPerson(alias: v.trim())));
                widget.onChanged(List.of(_items));
              },
              icon: const Icon(Icons.add, size: 16),
              label: const Text('添加'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 36)),
            ),
          ],
        ),
        if (_items.isEmpty) Text('没有识别到人物；也可以手动添加代号。', style: DreamType.small),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < _items.length; i++)
              Chip(
                label: Text(_items[i].alias),
                onDeleted: () {
                  setState(() => _items.removeAt(i));
                  widget.onChanged(List.of(_items));
                },
                backgroundColor: DreamColors.raised,
                deleteIconColor: DreamColors.textDim,
                labelStyle: DreamType.small.copyWith(color: DreamColors.text),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '只用梦里出现的称呼；不写真实姓名，分享时也更安全。',
          style: DreamType.small.copyWith(fontSize: 12),
        ),
      ],
    );
  }
}

/// S08 追问补全：最多两个问题，可逐条跳过，答案另存并可追溯。
class FollowupPage extends StatefulWidget {
  const FollowupPage({super.key, required this.dreamId});
  final int dreamId;

  @override
  State<FollowupPage> createState() => _FollowupPageState();
}

class _FollowupPageState extends State<FollowupPage> {
  late final AppScope slf = AppScope.of(context);
  List<Followup> _items = const [];
  final Map<int, TextEditingController> _ctrls = {};
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _init() async {
    final existing = await slf.misc.followupsFor(widget.dreamId);
    if (!mounted) return;
    if (existing.isNotEmpty) {
      setState(() {
        _items = existing;
        for (final f in existing) {
          _ctrls[f.id] = TextEditingController(text: f.answer ?? '');
        }
        _loading = false;
      });
      return;
    }
    await _generate();
  }

  Future<void> _generate() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final dream = await slf.dreams.byId(widget.dreamId);
    if (dream == null) return;
    if (!await slf.settings.consented('text')) {
      if (!mounted) return;
      final ok = await ensureConsent(context, 'text');
      if (!ok) {
        setState(() {
          _loading = false;
          _error = 'unauthorized';
        });
        return;
      }
    }
    final (cfg, key) = await slf.configAndKey();
    try {
      final qs = await slf.observations.reflectionQuestions(
        cfg: cfg,
        apiKey: key,
        dream: dream,
      );
      if (qs.isEmpty) {
        setState(() {
          _loading = false;
          _error = 'E11';
        });
        return;
      }
      final ids = <int>[];
      for (final q in qs.take(2)) {
        ids.add(await slf.misc.addFollowup(dreamId: dream.id, question: q));
      }
      final items = await slf.misc.followupsFor(dream.id);
      if (!mounted) return;
      setState(() {
        _items = items;
        for (final f in items) {
          _ctrls[f.id] = TextEditingController();
        }
        _loading = false;
      });
    } on AiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            e.code == AiErrorCode.notConfigured ||
                e.code == AiErrorCode.unauthorized
            ? 'E08'
            : 'E11';
      });
    }
  }

  Future<void> _saveAll() async {
    for (final f in _items) {
      final text = _ctrls[f.id]?.text.trim() ?? '';
      if (text.isEmpty && !f.skipped) {
        await slf.misc.answerFollowup(f.id, '');
      } else if (text.isNotEmpty) {
        await slf.misc.answerFollowup(f.id, text);
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: StudioBar(Relic.sail, title: const Text('追问补全')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('回答会另存为这场梦的补充材料，之后可以追溯；不想回答就跳过。', style: DreamType.small),
          const SizedBox(height: 16),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            NoticeView(
              notice: _error == 'E08' ? DreamNotice.e08 : DreamNotice.e11,
              onPrimary: _generate,
              onSecondary: () => Navigator.of(context).pop(),
            )
          else
            for (final f in _items) ...[
              DCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      f.question,
                      style: DreamType.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _ctrls[f.id],
                      minLines: 2,
                      maxLines: 4,
                      style: DreamType.body,
                      decoration: const InputDecoration(hintText: '可以简单写一两句话'),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => setState(() {
                          _ctrls[f.id]?.clear();
                        }),
                        child: const Text('跳过这一条'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: _items.isEmpty ? null : _saveAll,
              child: const Text('保存答案'),
            ),
          ),
        ),
      ),
    );
  }
}
