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
    _debounce = Timer(const Duration(milliseconds: 250), _run);
    setState(() {});
  }

  Future<void> _run() async {
    final kw = _ctrl.text.trim();
    if (kw.isEmpty) {
      setState(() {
        _items = const [];
        _searched = false;
      });
      return;
    }
    setState(() => _loading = true);
    final result = await slf.dreams.search(
      kw,
      includeSample: slf.state.sampleMode,
      mood: _mood?.code,
    );
    if (!mounted) return;
    setState(() {
      _items = result;
      _searched = true;
      _loading = false;
    });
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
                    kw.isEmpty ? '中文关键词直接检索原文、整理结果与人物' : '两字以内用包含匹配，三字及以上用索引',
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: InlineHint(
              '语义检索（F2.3，R2）未在本版启用；关键词结果始终可用。',
              icon: Icons.info_outline,
            ),
          ),
          const SizedBox(height: 8),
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
