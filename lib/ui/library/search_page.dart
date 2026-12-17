import '../../data/retrieval.dart' as retrieval;
import '../read/knowledge_page.dart';
import '../read/concept_page.dart';
import '../../ai/safety.dart';
import '../sculpture.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/notices.dart';
import '../../core/theme.dart';
import '../../services/app_scope.dart';
import '../common.dart';
import '../widgets.dart';
import 'dream_detail.dart';

/// S12 搜索：关键词搜索（R1）；语义检索在 R2 扩展，失败时回到关键词。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  late final AppScope slf = AppScope.of(context);
  final _ctrl = TextEditingController();
  Timer? _debounce;

  List<Dream> _items = const [];
  bool _searched = false;
  bool _loading = false;
  Mood? _mood;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  bool get _indexed =>
      _ctrl.text.trim().runes.length > 2 && slf.db.ftsTrigramAvailable;

  void _onChanged(String _) {
    _debounce?.cancel();
    _request++;
    _debounce = Timer(const Duration(milliseconds: 250), _run);
    setState(() {});
  }

  int _request = 0;
  List<retrieval.Match> _hits = [];
  List<Dream> _pool = [];
  String _message = '';
  String? _concept;
  String? _name;
  String _last = '';
  Future<void> _run() async {
    if (!mounted) return;
    _debounce?.cancel();
    final token = ++_request;
    _message = '';
    _concept = null;
    _hits = [];
    _pool = [];
    _last = _ctrl.text.trim();
    final kw = _ctrl.text.trim();
    if (kw.isEmpty) {
      setState(() {
        _items = const [];
        _searched = false;
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final exact = await slf.dreams.search(
        kw,
        includeSample: slf.state.sampleMode,
        mood: _mood?.code,
      );
      if (!mounted || token != _request) return;
      _items = exact;
      try {
        await KnowledgeBootstrap.forScope(slf).ensureLoaded();
        final index = await retrieval.Retrieval.load(slf.kb);
        final pool = await slf.dreams.list(
          readyOnly: true,
          limit: 1500,
          includeSample: slf.state.sampleMode,
          mood: _mood?.code,
        );
        final hits = index.rank(
          kw,
          {
            for (final d in [...exact, ...pool]) d.id: d,
          }.values.toList(),
          exact: exact.map((d) => d.id).toSet(),
        );
        final terms = index.terms(kw);
        final cards = await slf.kb.search(terms.firstOrNull ?? kw, limit: 4);
        if (!mounted || token != _request) return;
        _pool = pool;
        _hits = hits;
        _items = hits.map((h) => h.dream).toList();
        _concept = cards.firstOrNull?.card.conceptId;
        _name = cards.firstOrNull?.card.conceptName;
      } catch (_) {
        if (token == _request) _message = '暂时无法关联意象，保留关键词匹配';
      }
    } catch (_) {
      if (token == _request) {
        _items = [];
        _message = '检索未完成，重新输入可重试';
      }
    } finally {
      if (mounted && token == _request)
        setState(() {
          _searched = true;
          _loading = false;
        });
    }
  }

  Future<void> _refine() async {
    final token = _request;
    final kw = _last;
    final (cfg, key) = await slf.configAndKey();
    if (!mounted || token != _request) return;
    if (cfg.isExperience) {
      if (mounted) Crumbs.show(context, '当前使用本地搜索。云端精排需在 AI 服务设置自接向量模型。');
      return;
    }
    if (!await slf.settings.allows('embedding', cfg) ||
        cfg.embeddingModel.isEmpty) {
      if (mounted) setState(() => _message = '请先在 AI 服务设置里填写向量模型，并开启文本与向量授权。');
      return;
    }
    bool safe(Dream d) =>
        !d.isSample &&
        d.text.isNotEmpty &&
        SafetyGateway.evaluateLocal(d.text).level.allowsGeneration;
    final candidates = _hits.isEmpty
        ? [
            for (final d in _pool.where(safe).take(8))
              (dream: d, score: 0.0, reason: '近期原梦'),
          ]
        : _hits.where((e) => safe(e.dream)).take(8).toList();
    if (!mounted || token != _request) return;
    if (candidates.isEmpty ||
        !SafetyGateway.evaluateLocal(kw).level.allowsGeneration) {
      setState(() => _message = '暂时没有适合云端处理的片段。');
      return;
    }
    final ok = await confirmDialog(
      context,
      title: '本次云端精排',
      body:
          '向 ${Uri.parse(cfg.baseUrl).host} 发送搜索词和 ${candidates.length} 场已归档梦的开头（各最多 180 字）。已知姓名和联系方式会尽量替换，仍可能含隐私。共 ${candidates.length + 1} 次请求。',
      confirmLabel: '确认精排',
    );
    if (!mounted || token != _request || ok != true) return;
    setState(() {
      _loading = true;
      _message = '计算向量中…';
    });
    try {
      final ranked = await retrieval.Retrieval.rerank(kw, candidates, (
        t,
      ) async {
        if (!mounted || token != _request) throw StateError('cancelled');
        return slf.client.embed(cfg: cfg, apiKey: key, text: t);
      });
      if (!mounted || token != _request) return;
      final keep = ranked
          .where((h) => h.score > 0.12 || _hits.isNotEmpty)
          .toList();
      _hits = [...keep, ..._hits.where((h) => !candidates.contains(h))];
      _items = _hits.map((h) => h.dream).toList();
      _message = '按向量与本地匹配综合排序 · 仅本次有效';
    } catch (_) {
      if (token == _request) _message = '精排未完成，保留本地结果。可检查模型与额度后重试。';
    } finally {
      if (mounted && token == _request) setState(() => _loading = false);
    }
  }

  Future<void> _open(Dream d) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => DreamDetailPage(dreamId: d.id)));
    _run();
  }

  @override
  Widget build(BuildContext context) {
    final kw = _ctrl.text.trim();
    return Scaffold(
      appBar: StudioBar(
        Relic.books,
        title: const Text('搜索', style: DreamType.pageTitle),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _ctrl,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: _onChanged,
              onSubmitted: (_) => _run(),
              decoration: InputDecoration(
                hintText: '搜一个词，比如“楼梯”',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: kw.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清除',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _ctrl.clear();
                          _run();
                          setState(() {});
                        },
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                if (kw.isNotEmpty)
                  DPill(
                    _indexed ? '索引匹配' : '包含匹配',
                    color: _indexed ? DreamColors.moon : DreamColors.textDim,
                    icon: _indexed ? Icons.bolt : Icons.search,
                    dense: true,
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    kw.isEmpty
                        ? '输入原文或近义词，例如“火车”'
                        : '关键词与本地意象关联 · 最近 1500 场参与扩展',
                    style: DreamType.small.copyWith(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final m in Mood.values) ...[
                  ChoiceChip(
                    label: Text(m.label),
                    selected: _mood == m,
                    onSelected: (on) {
                      setState(() => _mood = on ? m : null);
                      _run();
                    },
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (kw.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (_concept != null)
                    TextButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ConceptPage(
                            conceptId: _concept!,
                            conceptName: _name,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.hub_outlined),
                      label: Text('资料 · ${_name ?? kw}'),
                    ),
                  if (!slf.isDemo &&
                      !slf.state.sampleMode &&
                      _pool.isNotEmpty &&
                      kw == _last)
                    TextButton.icon(
                      onPressed: _loading ? null : _refine,
                      icon: const Icon(Icons.auto_awesome_outlined),
                      label: const Text('云端精排'),
                    ),
                  if (_message.isNotEmpty)
                    Text(_message, style: DreamType.small),
                ],
              ),
            ),
          const Divider(),
          Expanded(child: _results(kw)),
        ],
      ),
    );
  }

  Widget _results(String kw) {
    if (_loading) return const LoadingBox(height: 200);
    if (kw.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: InlineHint('醒来记得的任何一个词都可以搜：意象、人物代号、情绪或一句话。'),
      );
    }
    if (!_searched) return const LoadingBox(height: 200);
    if (_items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          EmptyBlock(
            notice: DreamNotice.e12,
            onPrimary: () {
              _ctrl.clear();
              _run();
              setState(() {});
            },
            onSecondary: (_mood == null)
                ? null
                : () {
                    setState(() => _mood = null);
                    _run();
                  },
          ),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      itemCount: _items.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        if (index == _items.length) {
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('共 ${_items.length} 场', style: DreamType.small),
          );
        }
        final d = _items[index];
        return DCard(
          onTap: () => _open(d),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: HighlightedText(
                      d.title ?? '未命名',
                      keyword: kw,
                      maxLines: 1,
                      style: DreamType.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  MoodPill(d.moodEnum),
                ],
              ),
              const SizedBox(height: 6),
              _snippet(d, kw),
              if (index < _hits.length)
                Text(
                  _hits[index].reason,
                  style: DreamType.small.copyWith(color: DreamColors.moon),
                ),
            ],
          ),
        );
      },
    );
  }

  /// 命中片段：围绕关键词取上下文，并把关键词高亮。
  Widget _snippet(Dream d, String kw) {
    final text = d.text;
    final idx = text.indexOf(kw);
    final start = idx < 0 ? 0 : (idx - 24).clamp(0, text.length);
    final end = idx < 0
        ? (text.length < 90 ? text.length : 90)
        : (idx + kw.length + 60).clamp(0, text.length);
    final snippet =
        '${start > 0 ? '…' : ''}${text.substring(start, end)}${end < text.length ? '…' : ''}';
    return HighlightedText(
      snippet,
      keyword: kw,
      style: DreamType.small,
      maxLines: 3,
    );
  }
}
