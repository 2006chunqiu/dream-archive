import '../sculpture.dart';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/notices.dart';
import '../../core/theme.dart';
import '../../services/app_scope.dart';
import '../common.dart';
import '../record/draft_flow.dart';
import '../widgets.dart';

/// S14 梦境编辑：保存修订、或选择重新整理（重新整理会写入新的 proposal）。
class EditDreamPage extends StatefulWidget {
  const EditDreamPage({super.key, required this.dreamId});
  final int dreamId;

  @override
  State<EditDreamPage> createState() => _EditDreamPageState();
}

class _EditDreamPageState extends State<EditDreamPage> {
  late final AppScope slf = AppScope.of(context);
  final _text = TextEditingController();
  final _title = TextEditingController();
  final _summary = TextEditingController();

  Dream? _dream;
  Mood? _mood;
  int _intensity = 3;
  bool _isInterrupted = false;
  bool _loading = true;
  bool _saving = false;
  bool _extracting = false;
  bool _dirty = false;
  DreamNotice? _notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    _title.dispose();
    _summary.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final d = await slf.dreams.byId(widget.dreamId);
    if (!mounted) return;
    if (d == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _dream = d;
      _text.text = d.text;
      _title.text = d.title ?? '';
      _summary.text = d.summary ?? '';
      _mood = d.moodEnum;
      _intensity = d.moodIntensity ?? 3;
      _isInterrupted = d.isInterrupted;
      _loading = false;
      _dirty = false;
    });
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty) return true;
    return confirmDialog(
      context,
      title: '放弃未保存的修改？',
      body: '离开后本次编辑不会保存，原文保持不变。',
      confirmLabel: '放弃',
      cancelLabel: '继续编辑',
      danger: true,
    );
  }

  Future<void> _save() async {
    final text = _text.text.trim();
    if (text.isEmpty) {
      setState(() => _notice = DreamNotice.e05);
      return;
    }
    setState(() {
      _saving = true;
      _notice = null;
    });
    final d = _dream!;
    final symbols = (await slf.symbols.symbolsOfDream(d.id))
        .map(
          (s) => ProposedSymbol(
            name: s.name,
            kind: s.kind,
            quote: s.evidenceQuote,
          ),
        )
        .toList();
    final people = (await slf.symbols.peopleOfDream(d.id))
        .map((p) => ProposedPerson(alias: p.alias))
        .toList();
    await slf.dreams.updateContent(
      id: d.id,
      clean: text,
      title: _title.text.trim().isEmpty ? null : _title.text.trim(),
      summary: _summary.text.trim().isEmpty ? null : _summary.text.trim(),
      mood: _mood?.code,
      moodIntensity: _mood == null ? null : _intensity,
      isInterrupted: _isInterrupted,
      symbols: symbols,
      people: people,
    );
    slf.queueVersion.value++;
    if (!mounted) return;
    setState(() {
      _saving = false;
      _dirty = false;
    });
    Crumbs.show(context, '已保存');
    Navigator.of(context).pop(true);
  }

  /// 重新整理：以当前文本重新请求结构化提案，结果写回 proposal_json 并进入待确认。
  Future<void> _reextract() async {
    final d = _dream;
    if (d == null) return;
    if (_text.text.trim().isEmpty) {
      setState(() => _notice = DreamNotice.e05);
      return;
    }
    if (!await ensureConsent(context, 'text')) {
      if (!mounted) return;
      setState(() => _notice = DreamNotice.e07);
      return;
    }
    setState(() {
      _extracting = true;
      _notice = null;
    });
    // 先保存当前文本，保证整理的输入就是用户看到的文本。
    await slf.dreams.updateTranscript(d.id, _text.text.trim());
    final r = await slf.jobs.advance(
      d.id,
      manual: true,
      overrideText: _text.text.trim(),
    );
    slf.queueVersion.value++;
    if (!mounted) return;
    setState(() {
      _extracting = false;
      _dirty = false;
    });
    if (r.ok) {
      Crumbs.show(context, '已重新整理，请在确认页核对');
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => ReviewPage(dreamId: d.id)),
      );
    } else {
      setState(() => _notice = _noticeFor(r.message));
    }
  }

  DreamNotice _noticeFor(String? code) => switch (code) {
    'E08' => DreamNotice.e08,
    'E09' => DreamNotice.e09,
    'E10' => DreamNotice.e10,
    'E05' => DreamNotice.e05,
    _ => DreamNotice.e07,
  };

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: StudioBar(
          Relic.books,
          title: const Text('编辑梦境', style: DreamType.pageTitle),
          leading: BackButton(
            onPressed: () async {
              if (await _confirmDiscard() && context.mounted) {
                Navigator.of(context).pop();
              }
            },
          ),
        ),
        body: _loading
            ? const LoadingBox(height: 240)
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                children: [
                  if (_dream!.isSample)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: DPill(
                        '示例梦',
                        color: DreamColors.moon,
                        icon: Icons.badge_outlined,
                      ),
                    ),
                  const Text('原文', style: DreamType.label),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _text,
                    minLines: 8,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    style: DreamType.dreamBody.copyWith(
                      fontFamily: DreamType.serifFamily,
                      fontFamilyFallback: DreamType.serifFallback,
                    ),
                    onChanged: (_) => setState(() => _dirty = true),
                    decoration: const InputDecoration(hintText: '写下这场梦的原文'),
                  ),
                  const SizedBox(height: 6),
                  Text('修订前：${_dream!.revision} 场次记录', style: DreamType.small),
                  const SizedBox(height: 18),
                  const Text('标题', style: DreamType.label),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _title,
                    maxLength: 16,
                    onChanged: (_) => setState(() => _dirty = true),
                    decoration: const InputDecoration(hintText: '一句话概括这场梦'),
                  ),
                  const Text('摘要', style: DreamType.label),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _summary,
                    minLines: 2,
                    maxLines: 4,
                    onChanged: (_) => setState(() => _dirty = true),
                    decoration: const InputDecoration(hintText: '你希望以后翻到时记得什么'),
                  ),
                  const SizedBox(height: 12),
                  const Text('记录时的情绪', style: DreamType.label),
                  const SizedBox(height: 8),
                  MoodChips(
                    selected: _mood,
                    onChanged: (m) => setState(() {
                      _mood = m;
                      _dirty = true;
                    }),
                  ),
                  if (_mood != null) ...[
                    const SizedBox(height: 8),
                    IntensityPicker(
                      value: _intensity,
                      onChanged: (v) => setState(() {
                        _intensity = v;
                        _dirty = true;
                      }),
                    ),
                  ],
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _isInterrupted,
                    title: const Text('中途醒来'),
                    subtitle: const Text('梦没有讲完就醒了', style: DreamType.small),
                    onChanged: (v) => setState(() {
                      _isInterrupted = v;
                      _dirty = true;
                    }),
                  ),
                  if (_notice != null) ...[
                    const SizedBox(height: 8),
                    NoticeView(notice: _notice!),
                  ],
                  const SizedBox(height: 12),
                  if (_extracting)
                    TaskProgress(
                      label: '正在按新原文重新整理',
                      onCancel: () => setState(() => _extracting = false),
                    ),
                  const SizedBox(height: 8),
                  const InlineHint('保存会生成新的修订；依赖旧修订的个人观察会被标记为“来源已更新”。'),
                ],
              ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: (_saving || _extracting) ? null : _reextract,
                    child: const Text('重新整理'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: (_saving || _extracting) ? null : _save,
                    child: Text(_saving ? '保存中…' : '保存修订'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
