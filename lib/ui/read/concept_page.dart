import '../sculpture.dart';

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/kb_database.dart';
import '../../services/app_scope.dart';
import '../widgets.dart';
import 'knowledge_page.dart';
import 'read_with_knowledge_page.dart';

/// 概念详情：一个意象/情节的全部资料卡 + 图谱关系。
///
/// 方案 §五：图谱连接描述"相关主题""文本中出现"或"研究讨论"，
/// 边上标清关系类型和出处。首轮只做一跳关系。
class ConceptPage extends StatefulWidget {
  const ConceptPage({super.key, required this.conceptId, this.conceptName});

  final String conceptId;
  final String? conceptName;

  @override
  State<ConceptPage> createState() => _ConceptPageState();
}

class _ConceptPageState extends State<ConceptPage> {
  bool _loading = true;
  String _name = '';
  String _kind = '';
  String? _trad;
  String? _disambig;
  List<KbCard> _cards = const [];
  List<_Relation> _outgoing = const [];
  List<_Relation> _incoming = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final kb = AppScope.of(context).kb;

    final rows = await kb.query(
      'SELECT id, kind, name, name_trad, disambig FROM kb_concepts WHERE id = ?',
      [widget.conceptId],
    );
    if (rows.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final r = rows.first;

    final cards = await kb.cardsOfConcept(widget.conceptId);
    final rels = await kb.relations(widget.conceptId);

    // 反向关系：别的概念指向当前概念
    final inRows = await kb.query(
      '''
SELECT e.relation, e.from_id, e.rationale, k.name AS from_name, k.kind AS from_kind
FROM kb_edges e
LEFT JOIN kb_concepts k ON k.id = e.from_id
WHERE e.to_id = ?
ORDER BY e.relation''',
      [widget.conceptId],
    );

    if (!mounted) return;
    setState(() {
      _name = r['name'] as String;
      _kind = r['kind'] as String;
      _trad = r['name_trad'] as String?;
      _disambig = r['disambig'] as String?;
      _cards = cards;
      _outgoing = rels.map(_Relation.fromRow).toList();
      _incoming = inRows.map(_Relation.fromRow).toList();
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: StudioBar(
        Relic.orbit,
        title: Text(
          _name.isEmpty ? (widget.conceptName ?? '概念') : _name,
          style: DreamType.pageTitle,
        ),
        backgroundColor: DreamColors.night,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    DPill(_kindLabel(_kind), color: DreamColors.moon),
                    if (_trad != null && _trad!.isNotEmpty)
                      DPill(
                        '繁体 $_trad',
                        color: DreamColors.textDim,
                        dense: true,
                      ),
                    Text(
                      '${_cards.length} 张资料卡',
                      style: DreamType.small.copyWith(fontSize: 11),
                    ),
                  ],
                ),
                if (_disambig != null && _disambig!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  InlineHint(_disambig!),
                ],
                const SizedBox(height: 16),

                if (_cards.isEmpty)
                  DCard(
                    child: Column(
                      children: [
                        const Icon(
                          Icons.hourglass_empty,
                          size: 28,
                          color: DreamColors.textDim,
                        ),
                        const SizedBox(height: 8),
                        Text('这个意象暂时还没有可核验的资料', style: DreamType.body),
                        const SizedBox(height: 4),
                        const Text('等有经过审核的来源后再补充。', style: DreamType.small),
                      ],
                    ),
                  )
                else ...[
                  SectionTitle(
                    '资料（${_cards.length}）',
                    trailing: _cards.any((c) => c.canSupportAiClaim)
                        ? Text(
                            '含已核原文',
                            style: DreamType.small.copyWith(
                              fontSize: 11,
                              color: DreamColors.success,
                            ),
                          )
                        : null,
                  ),
                  for (final c in _cards) ...[
                    _CardTile(card: c),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 8),
                  if (_cards.any((c) => c.canSupportAiClaim))
                    SizedBox(
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          final citable = _cards
                              .where((c) => c.canSupportAiClaim)
                              .toList();
                          if (citable.isEmpty) {
                            Crumbs.show(context, '这些资料还没有可核验的原文，暂时不能用于解读');
                            return;
                          }
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ReadWithKnowledgePage(
                                cardIds: citable.map((c) => c.id).toList(),
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.auto_awesome, size: 18),
                        label: const Text('用这些资料帮我读梦'),
                      ),
                    ),
                ],

                if (_outgoing.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  const SectionTitle('相关概念'),
                  for (final r in _outgoing) ...[
                    _RelationTile(relation: r),
                    const SizedBox(height: 6),
                  ],
                ],
                if (_incoming.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const SectionTitle('被这些概念关联'),
                  for (final r in _incoming) ...[
                    _RelationTile(relation: r),
                    const SizedBox(height: 6),
                  ],
                ],
                const SizedBox(height: 20),
                const InlineHint('关系只表示主题相关，不表示因果或固定对应。'),
              ],
            ),
    );
  }

  static String _kindLabel(String kind) => switch (kind) {
    'image' => '意象',
    'action' => '动作',
    'role' => '人物角色',
    'place' => '地点',
    'sensation' => '身体感受',
    'emotion' => '情绪',
    'plot' => '情节',
    _ => kind,
  };
}

class _Relation {
  _Relation({
    required this.relation,
    required this.otherId,
    required this.otherName,
    required this.otherKind,
    this.rationale,
  });

  final String relation;
  final String otherId;
  final String otherName;
  final String otherKind;
  final String? rationale;

  static _Relation fromRow(Map<String, Object?> r) {
    final name = (r['to_name'] ?? r['from_name']) as String?;
    final kind = (r['to_kind'] ?? r['from_kind']) as String?;
    return _Relation(
      relation: r['relation'] as String,
      otherId: (r['to_id'] ?? r['from_id']) as String,
      otherName: name ?? (r['to_id'] ?? r['from_id']) as String,
      otherKind: kind ?? '',
      rationale: r['rationale'] as String?,
    );
  }

  /// 关系类型展示名（方案 §五 关系词表）。
  String get label => switch (relation) {
    'synonym' => '同义异体',
    'broader' => '上位主题',
    'appears_in' => '文本中出现',
    'discusses' => '主题联读',
    'contrasts' => '不同观点',
    _ => relation,
  };

  Color get color => switch (relation) {
    'synonym' => DreamColors.success,
    'broader' => DreamColors.moon,
    'appears_in' => DreamColors.warning,
    'discusses' => DreamColors.dream,
    'contrasts' => DreamColors.error,
    _ => DreamColors.textDim,
  };
}

class _RelationTile extends StatelessWidget {
  const _RelationTile({required this.relation});

  final _Relation relation;

  @override
  Widget build(BuildContext context) {
    return DCard(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ConceptPage(
            conceptId: relation.otherId,
            conceptName: relation.otherName,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          DPill(relation.label, color: relation.color, dense: true),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  relation.otherName,
                  style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
                ),
                if (relation.rationale != null &&
                    relation.rationale!.isNotEmpty)
                  Text(relation.rationale!, style: DreamType.small),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, size: 18, color: DreamColors.textDim),
        ],
      ),
    );
  }
}

class _CardTile extends StatelessWidget {
  const _CardTile({required this.card});

  final KbCard card;

  @override
  Widget build(BuildContext context) {
    return DCard(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => KnowledgeCardPage(cardId: card.id)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  card.title,
                  style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              DPill(
                card.evidenceLabel,
                color: card.canSupportAiClaim
                    ? DreamColors.success
                    : DreamColors.warning,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            card.statement,
            style: DreamType.small,
            maxLines: card.isGuide ? 8 : 3,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: [
              DPill(card.kindLabel, color: DreamColors.textDim, dense: true),
              if (card.era != null && card.era!.isNotEmpty)
                DPill(card.era!, color: DreamColors.textDim, dense: true),
            ],
          ),
        ],
      ),
    );
  }
}
