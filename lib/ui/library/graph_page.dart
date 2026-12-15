import '../sculpture.dart';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/notices.dart';
import '../../core/theme.dart';
import '../../services/app_scope.dart';
import '../common.dart';
import '../read/read_page.dart';
import '../widgets.dart';

/// S15 意象图谱（F2.5）：共现与出场次数，可从节点进入来源。
///
/// 初版按文档的备选方案实现为“共现列表”（图谱可简化为共现列表），
/// 点击词条进入出处与来源原话，不引入额外绘图依赖。
class GraphPage extends StatefulWidget {
  const GraphPage({super.key});

  @override
  State<GraphPage> createState() => _GraphPageState();
}

class _GraphPageState extends State<GraphPage> {
  late final AppScope slf = AppScope.of(context);
  List<SymbolStat> _symbols = const [];
  final Map<int, List<({int otherId, String name, int count})>> _co = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final symbols = await slf.symbols.list();
    final co = <int, List<({int otherId, String name, int count})>>{};
    for (final s in symbols.take(20)) {
      co[s.symbolId] = await slf.symbols.cooccurrence(s.symbolId);
    }
    if (!mounted) return;
    setState(() {
      _symbols = symbols;
      _co
        ..clear()
        ..addAll(co);
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return DPage(
      relic: Relic.books,
      title: '意象图谱',
      subtitle:
          '共现列表 · 样本 ${_symbols.isEmpty ? 0 : _symbols.first.totalDreams} 场',
      child: _loading
          ? const LoadingBox(height: 240)
          : _symbols.isEmpty
          ? NoticeView(notice: DreamNotice.e14(0))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const InlineHint('按出现次数排序；每一行列出常与它同时出现在同一场梦里的意象。'),
                const SizedBox(height: 12),
                for (final s in _symbols) ...[
                  _SymbolCoRow(
                    symbol: s,
                    co: _co[s.symbolId] ?? const [],
                    onOpen: () => _open(s.symbolId),
                    onOpenOther: _open,
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 8),
                const InlineHint('只统计已确认的梦；示例梦不参与共现。'),
              ],
            ),
    );
  }

  Future<void> _open(int symbolId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SymbolEntryPage(symbolId: symbolId)),
    );
    _load();
  }
}

class _SymbolCoRow extends StatelessWidget {
  const _SymbolCoRow({
    required this.symbol,
    required this.co,
    required this.onOpen,
    required this.onOpenOther,
  });

  final SymbolStat symbol;
  final List<({int otherId, String name, int count})> co;
  final VoidCallback onOpen;
  final void Function(int symbolId) onOpenOther;

  @override
  Widget build(BuildContext context) {
    return DCard(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: DreamColors.dream.withValues(
                    alpha:
                        0.25 +
                        0.5 *
                            (symbol.dreamCount /
                                (symbol.totalDreams == 0
                                    ? 1
                                    : symbol.totalDreams)),
                  ),
                ),
                child: Text(
                  '${symbol.dreamCount}',
                  style: DreamType.small.copyWith(color: DreamColors.text),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  symbol.name,
                  style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              DPill(
                symbol.kindEnum.label,
                color: DreamColors.textDim,
                dense: true,
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, color: DreamColors.textDim),
            ],
          ),
          if (co.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in co.take(4))
                  GestureDetector(
                    onTap: () => onOpenOther(c.otherId),
                    child: DPill(
                      '${c.name} ×${c.count}',
                      color: DreamColors.moon,
                      dense: true,
                    ),
                  ),
              ],
            ),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('还没有与其他意象同时出现', style: DreamType.small),
            ),
        ],
      ),
    );
  }
}
