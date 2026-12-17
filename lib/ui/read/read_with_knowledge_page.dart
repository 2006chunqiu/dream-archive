import 'personal_reading_page.dart';
import '../sculpture.dart';
import '../../data/retrieval.dart';
import 'knowledge_page.dart';
import '../library/dream_detail.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../ai/knowledge_interpretation.dart';
import '../../ai/redaction.dart';
import '../../ai/safety.dart';
import '../../core/theme.dart';
import '../../data/kb_database.dart';
import '../../services/app_scope.dart';
import '../widgets.dart';

/// 「用这些资料帮我读梦」：把选中的资料卡与用户选中的个人记录一起交给模型，
/// 结果经双道校验后再展示（方案 §五 / §十）。
class ReadWithKnowledgePage extends StatefulWidget {
  const ReadWithKnowledgePage({super.key, required this.cardIds});

  final List<String> cardIds;

  @override
  State<ReadWithKnowledgePage> createState() => _ReadWithKnowledgePageState();
}

class _ReadWithKnowledgePageState extends State<ReadWithKnowledgePage> {
  List<KbCard> _cards = const [];
  List<PersonalEvidence> _personal = const [];
  final Set<int> _selectedPersonal = {};
  bool _matched = false;
  Map<int, int> _revisions = {};
  bool _loading = true;
  Future<bool> _fresh(AppScope scope, List<PersonalEvidence> items) async {
    final logs = await scope.misc.recentPreSleep(limit: 5);
    for (final e in items) {
      if (e.id.startsWith('dream_')) {
        final id = int.parse(e.id.substring(6));
        final d = await scope.dreams.byId(id);
        if (d == null || d.isSample || d.revision != _revisions[id])
          return false;
      } else if (!logs.any((l) => l.highlight?.trim() == e.text)) {
        return false;
      }
    }
    return true;
  }

  bool _running = false;
  String? _error;
  KnowledgeInterpretation? _result;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final archive = AppScope.of(context);
    final kb = archive.kb;
    final cards = <KbCard>[];
    for (final id in widget.cardIds.toSet()) {
      final c = await kb.card(id);
      if (c != null) cards.add(c);
    }
    final pool = await archive.dreams.list(limit: 1500, readyOnly: true);
    final index = await Retrieval.load(kb);
    final topics = cards.map((c) => c.conceptName ?? c.title).toSet();
    final ranked = index.rank(topics.join(' '), pool);
    final dreams = ranked.isEmpty
        ? pool.take(5).toList()
        : ranked.map((m) => m.dream).take(5).toList();
    _matched = ranked.isNotEmpty;
    _revisions = {for (final d in dreams) d.id: d.revision};
    final recent = await archive.misc.recentPreSleep(limit: 5);
    final highlights = recent
        .map((r) => r.highlight ?? '')
        .where((h) => h.trim().isNotEmpty)
        .toList();
    final personal = collectPersonalEvidence(
      dreams: dreams,
      preSleepHighlights: highlights,
    );
    if (!mounted) return;
    setState(() {
      _cards = cards;
      _personal = personal;
      _loading = false;
    });
  }

  Future<void> _run() async {
    if (_running) return;
    final chosen = [
      for (var i = 0; i < _personal.length; i++)
        if (_selectedPersonal.contains(i)) _personal[i],
    ];
    if (chosen.isEmpty) {
      setState(() => _error = '请至少选择一条你自己的记录。');
      return;
    }
    if (chosen.any(
      (entry) =>
          !SafetyGateway.evaluateLocal(entry.text).level.allowsGeneration,
    )) {
      setState(() {
        _result = null;
        _error = '这次暂停生成式解读，你仍可以回看原梦和资料。';
      });
      return;
    }
    setState(() {
      _running = true;
      _error = null;
      _result = null;
    });

    final scope = AppScope.of(context);
    try {
      final revisions = <String, int>{};
      final cards = <KbCard>[];
      for (final selected in _cards) {
        final current = await scope.kb.card(selected.id);
        if (current == null || !current.canSupportAiClaim) continue;
        cards.add(current);
        revisions[current.id] = current.revision;
      }
      if (cards.isEmpty) {
        if (mounted) setState(() => _error = '暂无可用于解读的核验资料卡。');
        return;
      }
      final (cfg, apiKey) = await scope.configAndKey();
      if (!mounted) return;
      if (!cfg.isConfigured) {
        setState(() => _error = '请先配置可用的文本模型服务。');
        return;
      }
      if (!scope.isDemo && !await scope.settings.consented('text')) {
        if (mounted) setState(() => _error = '请先在「我的 → AI 设置」开启文本处理授权。');
        return;
      }
      if (!mounted) return;
      final host = Uri.tryParse(cfg.baseUrl)?.host ?? '';
      final allowed =
          scope.isDemo ||
          await confirmDialog(
            context,
            title: '确认本次解读',
            body:
                '将把勾选的 ${chosen.length} 条个人片段在本机替换已识别的姓名及联系方式后，'
                '与相关资料发送给 ${cfg.label}'
                '${host.isEmpty ? '' : '（$host）'}，用于本次 AI 解读。',
            confirmLabel: '同意并生成',
          );
      if (allowed != true || !mounted) return;
      final people = await scope.symbols.people();
      final knownNames = [
        for (final person in people)
          if (person.displayName case final String name) name,
      ];
      if (!mounted) return;
      final system = KnowledgeInterpretation.systemPrompt();
      final user = KnowledgeInterpretation.userPrompt(
        personal: [
          for (final entry in chosen)
            {
              'label': entry.label,
              'text': Redactor.apply(entry.text, knownPeople: knownNames).text,
            },
        ],
        cards: cards,
      );
      final validator = InterpretationValidator(
        kb: scope.kb,
        cardIds: revisions.keys.toList(),
        expectedRevisions: revisions,
        personalIds: chosen.map((entry) => entry.id).toList(),
      );
      for (var attempt = 0; attempt < 2; attempt++) {
        if (!mounted || !await _fresh(scope, chosen))
          throw StateError('stale evidence');
        final raw = await scope.client.chat(
          cfg: cfg,
          apiKey: apiKey,
          system: system,
          user: user,
          feature: 'knowledge_interpretation',
          temperature: 0.4,
          maxTokens: 1400,
        );
        try {
          if (!await _fresh(scope, chosen)) throw StateError('stale evidence');
          final result = await validator.validate(raw);
          if (mounted) {
            setState(() {
              _cards = cards;
              _result = result;
            });
          }
          return;
        } on InterpretationValidationError {
          if (attempt == 1) rethrow;
        }
      }
    } catch (_) {
      if (mounted) setState(() => _error = '这次没能得到可引用的解读。你仍可以查看资料卡。');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: StudioBar(
        Relic.orbit,
        title: const Text('用资料读梦', style: DreamType.pageTitle),
        backgroundColor: DreamColors.night,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              children: [
                if (_cards.isNotEmpty) ...[
                  ReadingEntry(pinned: _cards.first.id),
                  const SizedBox(height: 14),
                ],
                const SectionTitle('选中的资料'),
                for (final c in _cards) ...[
                  DCard(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.title,
                          style: DreamType.body.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(c.statement, style: DreamType.small),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          children: [
                            DPill(
                              c.kindLabel,
                              color: DreamColors.moon,
                              dense: true,
                            ),
                            DPill(
                              c.evidenceLabel,
                              color: c.canSupportAiClaim
                                  ? DreamColors.success
                                  : DreamColors.warning,
                              dense: true,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 12),
                SectionTitle('选你的记录'),
                Text(
                  _matched
                      ? '从你的梦中按意象和近义词检索，最多展示五场相关梦。'
                      : '没有匹配的意象，以下是最近的梦，可自行选择。',
                  style: DreamType.small,
                ),
                const InlineHint('只有你勾选的记录会发给你配置的模型服务；未勾选的内容不会离开本机。'),
                if (_personal.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      '还没有可用的记录。先去记一场梦或做一次睡前打点。',
                      style: DreamType.small,
                    ),
                  )
                else
                  for (var i = 0; i < _personal.length; i++)
                    CheckboxListTile(
                      value: _selectedPersonal.contains(i),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _selectedPersonal.add(i);
                        } else {
                          _selectedPersonal.remove(i);
                        }
                      }),
                      title: Text(_personal[i].label, style: DreamType.small),
                      subtitle: Text(
                        _personal[i].text,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: _running ? null : _run,
                    icon: _running
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome, size: 18),
                    label: Text(_running ? '正在整理…' : '用这些资料帮我读梦'),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: DreamColors.raised,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(_error!, style: DreamType.small),
                  ),
                ],
                if (_result != null) ...[
                  const SizedBox(height: 20),
                  const SectionTitle('个人记录'),
                  Wrap(
                    children: [
                      for (final p in _personal)
                        if (p.id.startsWith('dream_') &&
                            _result!.observations.any(
                              (o) => o.personalRefs.contains(p.id),
                            ))
                          TextButton.icon(
                            icon: const Icon(Icons.launch, size: 16),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => DreamDetailPage(
                                  dreamId: int.parse(p.id.substring(6)),
                                ),
                              ),
                            ),
                            label: Text(p.label),
                          ),
                    ],
                  ),
                  for (final o in _result!.observations)
                    _Block(
                      text: o.text,
                      refs: o.personalRefs
                          .map((id) => _personalLabel(id))
                          .toList(),
                      refLabel: '依据',
                    ),
                  const SizedBox(height: 16),
                  const SectionTitle('外部参考'),
                  for (final c in _cards)
                    if (_result!.knowledgeViews.any(
                      (v) => v.cardRefs.contains(c.id),
                    ))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(c.title),
                        subtitle: Text(
                          '修订 ${c.revision} · ${c.evidences.where((e) => e.role == "support" && e.evidenceState == "verbatim").map((e) => [e.sourceTitle, e.locator].whereType<String>().join(" ")).join("、")}',
                        ),
                        trailing: const Icon(Icons.open_in_new),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => KnowledgeCardPage(
                              cardId: c.id,
                              revision: c.revision,
                            ),
                          ),
                        ),
                      ),
                  for (final v in _result!.knowledgeViews)
                    _Block(
                      text: v.text,
                      refs: v.cardRefs
                          .map((id) => _cardLabel(id, v.viewType))
                          .toList(),
                      refLabel: '出处',
                      tag: v.scope,
                    ),
                  if (_result!.missingTopics.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const SectionTitle('资料缺口'),
                    Text(
                      _result!.missingTopics.join('、'),
                      style: DreamType.small,
                    ),
                  ],
                  if (_result!.questions.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const SectionTitle('可以继续想一想'),
                    for (final q in _result!.questions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text('· $q', style: DreamType.small),
                      ),
                  ],
                ],
              ],
            ),
    );
  }

  String _personalLabel(String id) {
    for (final p in _personal) {
      if (p.id == id) return p.label;
    }
    return id;
  }

  String _cardLabel(String id, String viewType) {
    for (final c in _cards) {
      if (c.id == id) return '${c.title}（${c.viewLabel}）';
    }
    return id;
  }
}

class _Block extends StatelessWidget {
  const _Block({
    required this.text,
    required this.refs,
    required this.refLabel,
    this.tag,
  });

  final String text;
  final List<String> refs;
  final String refLabel;
  final String? tag;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text, style: DreamType.body),
            const SizedBox(height: 8),
            if (refs.isNotEmpty)
              Text(
                '$refLabel：${refs.join('、')}',
                style: DreamType.small.copyWith(fontSize: 11),
              ),
            if (tag != null && tag!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  tag!,
                  style: DreamType.small.copyWith(fontSize: 11),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 便于调试预览：把结果序列化。
String interpretationToJson(KnowledgeInterpretation r) => jsonEncode({
  'observations': r.observations.map((e) => e.toJson()).toList(),
  'knowledge_views': r.knowledgeViews.map((e) => e.toJson()).toList(),
  'questions': r.questions,
  'missing_topics': r.missingTopics,
});
