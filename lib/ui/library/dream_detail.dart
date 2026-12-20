import '../sculpture.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/models.dart';
import '../../core/notices.dart';
import '../../core/theme.dart';
import '../../core/time.dart';
import '../../services/app_scope.dart';
import '../common.dart';
import '../create/dream_create.dart';
import '../read/multi_lens_page.dart';
import '../read/personal_reading_page.dart';
import '../read/read_page.dart';
import '../record/draft_flow.dart';
import '../record/pre_sleep_page.dart';
import '../widgets.dart';
import 'edit_page.dart';

/// S13 梦境详情：原文在前，整理在后；词条可直达来源。
class DreamDetailPage extends StatefulWidget {
  const DreamDetailPage({super.key, required this.dreamId});
  final int dreamId;

  @override
  State<DreamDetailPage> createState() => _DreamDetailPageState();
}

class _DreamDetailPageState extends State<DreamDetailPage> {
  late final AppScope slf = AppScope.of(context);
  AudioPlayer? _audio;
  bool _preparing = false;

  Dream? _dream;
  List<Map<String, Object?>> _similar = const [];
  List<DreamSymbolLink> _symbols = const [];
  List<PersonLink> _people = const [];
  List<Interpretation> _observations = const [];
  List<Followup> _followups = const [];
  PreSleepLog? _preSleep;
  bool _loading = true;
  bool _missing = false;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _audio?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final d = await slf.dreams.byId(widget.dreamId);
    if (!mounted) return;
    if (d == null) {
      setState(() {
        _missing = true;
        _loading = false;
      });
      return;
    }
    final similar = await slf.dreams.relatedDreams(d.id);
    final symbols = await slf.symbols.symbolsOfDream(d.id);
    final people = await slf.symbols.peopleOfDream(d.id);
    final observations = await slf.symbols.interpretationsForDream(d.id);
    final followups = await slf.misc.followupsFor(d.id);
    // U02：按夜晚日期关联当天的睡前打点。
    final preSleep = await slf.misc.preSleep(d.nightDate);
    if (!mounted) return;
    setState(() {
      _dream = d;
      _similar = similar;
      _symbols = symbols;
      _people = people;
      _observations = observations
          .where((o) => o.safetyFlag != 'question')
          .toList();
      _followups = followups;
      _preSleep = preSleep;
      _loading = false;
    });
  }

  Future<void> _reload() => _load();

  Future<void> _togglePlay() async {
    final path = _dream?.audioPath;
    if (path == null || _preparing) return;
    try {
      _preparing = true;
      final player = _audio ??= AudioPlayer();
      if (_playing) {
        await player.pause();
        if (mounted) setState(() => _playing = false);
        return;
      }
      if (player.audioSource == null) {
        final abs = slf.storage.absolute(path);
        if (!await File(abs).exists()) {
          if (mounted) Crumbs.show(context, '录音文件缺失，文字仍保留', error: true);
          return;
        }
        if (!mounted) return;
        await player.setFilePath(abs);
      } else if (player.processingState == ProcessingState.completed) {
        await player.seek(Duration.zero);
      }
      if (!mounted) return;
      setState(() => _playing = true);
      _preparing = false;
      await player.play();
      if (mounted && player.processingState == ProcessingState.completed)
        setState(() => _playing = false);
    } catch (_) {
      if (mounted) {
        setState(() => _playing = false);
        Crumbs.show(context, '回听失败，文字仍保留', error: true);
      }
    } finally {
      _preparing = false;
    }
  }

  Future<void> _delete() async {
    final d = _dream;
    if (d == null) return;
    var keepCreations = false;
    final ok = await confirmDialog(
      context,
      title: DreamNotice.e25.title,
      body: DreamNotice.e25.body,
      confirmLabel: DreamNotice.e25.primaryAction ?? '删除',
      danger: true,
      extra: StatefulBuilder(
        builder: (ctx, setLocal) => CheckboxListTile(
          value: keepCreations,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('保留由它生成的创作（解除源关联）'),
          subtitle: const Text('副本仍可能包含原文', style: DreamType.small),
          onChanged: (v) => setLocal(() => keepCreations = v ?? false),
        ),
      ),
    );
    if (!ok || !mounted) return;
    await slf.dreams.deleteDream(d.id, keepCreations: keepCreations);
    slf.queueVersion.value++;
    if (!mounted) return;
    Navigator.of(context).pop();
    Crumbs.show(context, '已删除');
  }

  Future<void> _push(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: StudioBar(
          Relic.books,
          title: const Text('梦境详情', style: DreamType.pageTitle),
        ),
        body: const LoadingBox(height: 240),
      );
    }
    final d = _dream;
    if (_missing || d == null) {
      return Scaffold(
        appBar: StudioBar(
          Relic.books,
          title: const Text('梦境详情', style: DreamType.pageTitle),
          leading: BackButton(onPressed: () => Navigator.of(context).pop()),
        ),
        body: const Padding(
          padding: EdgeInsets.all(DreamSpace.pagePadding),
          child: NoticeView(notice: DreamNotice.e16),
        ),
      );
    }
    final ready = d.status == DreamStatus.ready;
    return Scaffold(
      appBar: StudioBar(
        Relic.books,
        title: Text(d.title ?? '梦境详情', style: DreamType.pageTitle, maxLines: 1),
        actions: [
          IconButton(
            tooltip: '编辑',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _push(EditDreamPage(dreamId: d.id)),
          ),
          IconButton(
            tooltip: '删除',
            icon: const Icon(Icons.delete_outline),
            onPressed: _delete,
          ),
        ],
      ),
      bottomNavigationBar: _bottomBar(d, ready),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          _metaRow(d),
          const SizedBox(height: 12),
          _originalCard(d),
          if (d.audioPath != null) ...[
            const SizedBox(height: 8),
            _audioTile(d),
          ],
          if (!ready) ...[
            const SizedBox(height: 12),
            NoticeView(
              notice: DreamNotice.e04,
              onPrimary: () => _push(ReviewPage(dreamId: d.id)),
            ),
          ],
          const SizedBox(height: 20),
          _structured(d, ready),
          const SizedBox(height: 12),
          // U02：把「昨晚的背景」直接放在详情里，按夜晚日期关联打点。
          _backgroundCard(d),
          if (ready && !d.isSample && _similar.isNotEmpty) ...[
            const SizedBox(height: 20),
            const SectionTitle('相似梦 · 按共同意象'),

            for (final item in _similar)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text((item['title'] as String?) ?? '未命名的梦'),
                subtitle: Text(
                  "${item['night_date']} · 共同意象  ${item['shared']}",
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _push(DreamDetailPage(dreamId: item['id'] as int)),
              ),
          ],
          if (_followups.any((f) => (f.answer ?? '').isNotEmpty)) ...[
            const SizedBox(height: 20),
            const SectionTitle('追问补全'),
            for (final f in _followups.where(
              (f) => (f.answer ?? '').isNotEmpty,
            ))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: DCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(f.question, style: DreamType.small),
                      const SizedBox(height: 6),
                      Text(f.answer!, style: DreamType.body),
                    ],
                  ),
                ),
              ),
          ],
          if (ready && _observations.isNotEmpty) ...[
            const SizedBox(height: 20),
            SectionTitle(
              '个人观察',
              trailing: Text(
                '${_observations.length} 条',
                style: DreamType.small,
              ),
            ),
            for (final o in _observations) ...[
              _ObservationTile(interp: o),
              const SizedBox(height: 8),
            ],
          ],

          const SizedBox(height: 16), const Divider(),
          if (ready && !d.isSample)
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('梦中知道自己在做梦'),
              subtitle: const Text('标为清醒梦，计入七日观察'),
              value: d.isLucid,
              onChanged: (v) async {
                try {
                  await slf.db.run('UPDATE dreams SET is_lucid=? WHERE id=?', [
                    v ? 1 : 0,
                    d.id,
                  ]);
                  if (mounted) await _load();
                } catch (_) {
                  if (context.mounted)
                    Crumbs.show(context, '未能更改标记，请重试', error: true);
                }
              },
            ),
        ],
      ),
    );
  }

  /// U02：昨晚的背景（按夜晚日期关联睡前打点）。
  ///
  /// 有记录时展示「印象最深的一件事」与可选的情绪/强度/补充；
  /// 没记录时提供一个直接补记的入口，而不是让用户自己去找睡前打点页。
  Widget _backgroundCard(Dream d) {
    final log = _preSleep;
    if (log == null || !log.hasHighlight) {
      return DCard(
        child: Row(
          children: [
            const Icon(
              Icons.nights_stay_outlined,
              size: 18,
              color: DreamColors.textDim,
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                '这场梦对应的那晚没有背景记录。补一句，以后回看更容易想起当时发生了什么',
                style: DreamType.small,
              ),
            ),
            TextButton(
              onPressed: () async {
                await _push(PreSleepPage(initialDate: d.nightDate));
                _reload();
              },
              child: const Text('补记'),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          '昨晚的背景',
          trailing: log.isBackfilled
              ? const Text('事后补记', style: DreamType.small)
              : TextButton(
                  onPressed: () async {
                    await _push(PreSleepPage(initialDate: d.nightDate));
                    _reload();
                  },
                  child: const Text('编辑'),
                ),
        ),
        DCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(log.highlight!, style: DreamType.body),
              if ((log.highlightDetail ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(log.highlightDetail!, style: DreamType.small),
              ],
              if (log.highlightEmotion != null ||
                  log.highlightIntensity != null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (log.highlightEmotion != null)
                      DPill(log.highlightEmotion!, color: DreamColors.moon),
                    if (log.highlightIntensity != null)
                      DPill(
                        '强度 ${log.highlightIntensity}',
                        color: DreamColors.textDim,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        const InlineHint('这两段记录可以并排看：白天发生的事与梦里出现的内容，是否有相似的心情或处境，由你自己判断。'),
      ],
    );
  }

  Widget _metaRow(Dream d) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DPill(
          DreamTime.dateFromKey(d.nightDate),
          icon: Icons.nightlight_outlined,
        ),
        if (d.status != DreamStatus.ready) StatusChip(d.status),
        if (d.moodEnum != null)
          MoodPill(d.moodEnum, intensity: d.moodIntensity),
        if (d.isLucid) const DPill('清醒梦', color: DreamColors.moon),
        if (d.isNightmare) const DPill('噩梦', color: DreamColors.error),
        if (d.isInterrupted) const DPill('中途醒来', color: DreamColors.warning),
        if (d.revision > 1) Text('修订 ${d.revision}', style: DreamType.small),
      ],
    );
  }

  Widget _originalCard(Dream d) {
    return DCard(
      color: const Color(0xfff9f0dd),
      border: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.format_quote_rounded,
                size: 22,
                color: DreamColors.gold,
              ),
              const SizedBox(width: 6),
              const Text('原话', style: DreamType.label),
              const Spacer(),
              if (d.isSample)
                const DPill('示例', color: DreamColors.moon, dense: true),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            d.text.isEmpty ? '（还没有文字）' : d.text,
            style: DreamType.dreamBody.copyWith(
              fontFamily: DreamType.serifFamily,
              fontFamilyFallback: DreamType.serifFallback,
            ),
          ),
        ],
      ),
    );
  }

  Widget _audioTile(Dream d) {
    return DCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      onTap: _togglePlay,
      child: Row(
        children: [
          Icon(
            _playing ? Icons.pause_circle : Icons.play_circle,
            color: DreamColors.dream,
            size: 34,
          ),
          const SizedBox(width: 10),
          Text(
            _playing
                ? '暂停'
                : (slf.isDemo &&
                          (d.audioPath?.startsWith('recordings/linyu_') ??
                              false)
                      ? '回听合成朗读'
                      : '回听录音'),
            style: DreamType.body,
          ),
          const Spacer(),
          Text(DreamTime.mmssFromMs(d.audioDurationMs), style: DreamType.small),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _structured(Dream d, bool ready) {
    return DCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('整理', style: DreamType.label),
          const SizedBox(height: 10),
          if ((d.summary ?? '').isNotEmpty &&
              !d.text.contains(d.summary!.trim())) ...[
            Text(d.summary!, style: DreamType.body),
            const SizedBox(height: 10),
          ],
          if (_symbols.isEmpty && _people.isEmpty)
            InlineHint(ready ? '没有识别到意象或人物，可以编辑后重新整理。' : '确认入库后会在这里显示意象与人物。')
          else ...[
            if (_symbols.isNotEmpty) ...[
              const Text('意象', style: DreamType.small),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in _symbols)
                    ActionChip(
                      avatar: Icon(
                        _kindIcon(s.kindEnum),
                        size: 16,
                        color: DreamColors.moon,
                      ),
                      label: Text(s.name),
                      onPressed: () =>
                          _push(SymbolEntryPage(symbolId: s.symbolId)),
                    ),
                ],
              ),
              const SizedBox(height: 14),
            ],
            if (_people.isNotEmpty) ...[
              const Text('人物', style: DreamType.small),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in _people)
                    DPill(
                      p.label,
                      color: DreamColors.textDim,
                      icon: Icons.person_outline,
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  static IconData _kindIcon(SymbolKind k) => switch (k) {
    SymbolKind.place => Icons.place_outlined,
    SymbolKind.animal => Icons.pets_outlined,
    SymbolKind.person => Icons.person_outline,
    SymbolKind.action => Icons.directions_run,
    SymbolKind.feeling => Icons.favorite_border,
    _ => Icons.category_outlined,
  };

  Widget _bottomBar(Dream d, bool ready) {
    if (!ready) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: () => _push(ReviewPage(dreamId: d.id)),
            child: const Text('继续校对并确认'),
          ),
        ),
      );
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _push(ContinuationStartPage(dreamId: d.id)),
                child: const Text('续写'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () => _push(CardComposePage(dreamId: d.id)),
                child: const Text('卡片'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: () => _push(
                  d.isSample
                      ? MultiLensPage(dreamId: d.id)
                      : PersonalReadingPage(dreamId: d.id),
                ),
                child: Text(d.isSample ? '观察' : '解梦'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 观察条目：正文 + 引用编号 + 共鸣标记。
class _ObservationTile extends StatelessWidget {
  const _ObservationTile({required this.interp});
  final Interpretation interp;

  @override
  Widget build(BuildContext context) {
    final stale = interp.safetyFlag == 'stale';
    return DCard(
      border: stale ? DreamColors.warning.withValues(alpha: 0.5) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome, size: 14, color: DreamColors.moon),
              const SizedBox(width: 6),
              Text('AI 生成 · ${interp.lensEnum.label}', style: DreamType.small),
              const Spacer(),
              if (stale)
                const DPill('来源已更新', color: DreamColors.warning, dense: true),
            ],
          ),
          const SizedBox(height: 8),
          Text(interp.content, style: DreamType.body),
          if (interp.evidence.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in interp.evidence)
                  DPill(e.id, color: DreamColors.moon, dense: true),
              ],
            ),
          ],
          if ((interp.userNote ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('我的理解：${interp.userNote}', style: DreamType.small),
          ],
        ],
      ),
    );
  }
}
