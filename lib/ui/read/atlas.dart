import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../services/app_scope.dart';
import '../sculpture.dart';
import 'orbit_map.dart';
import 'concept_page.dart';
import 'knowledge_page.dart';

class Atlas extends StatefulWidget {
  const Atlas({super.key, this.initial});
  final String? initial;
  @override
  State<Atlas> createState() => _AtlasState();
}

class _AtlasState extends State<Atlas> {
  List<Map<String, Object?>>? names;
  List<Map<String, Object?>> edges = [];
  String? id, error;
  bool busy = true;
  int seq = 0;
  @override
  void initState() {
    super.initState();
    load(widget.initial);
  }

  Future<void> load(String? next) async {
    final k = ++seq;
    final app = AppScope.of(context);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await KnowledgeBootstrap.forScope(app).ensureLoaded();
      final all = names ?? await app.kb.concepts();
      if (all.isEmpty) throw StateError('empty');
      final center = all.any((e) => e['id'] == next)
          ? next!
          : all.any((e) => e['id'] == 'exam')
          ? 'exam'
          : all.first['id'] as String;
      final links = await app.kb.query(
        '''SELECT c.id,c.name,e.relation,e.rationale,e.card_id,e.from_id FROM kb_edges e
 JOIN kb_concepts c ON c.id=CASE WHEN e.from_id=? THEN e.to_id ELSE e.from_id END
 WHERE e.from_id=? OR e.to_id=? ORDER BY c.name''',
        [center, center, center],
      );
      if (mounted && k == seq)
        setState(() {
          id = center;
          edges = links;
          names = all;
          busy = false;
        });
    } catch (_) {
      if (mounted && k == seq)
        setState(() {
          busy = false;
          error = '知识库暂时无法读取';
        });
    }
  }

  void open(String concept) => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => ConceptPage(conceptId: concept)),
  );
  @override
  Widget build(BuildContext context) {
    final title = names?.firstWhere((r) => r['id'] == id)['name'] as String?;
    return Scaffold(
      appBar: StudioBar(Relic.orbit, title: const Text('意象关系图')),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : error != null
          ? Center(
              child: TextButton(
                onPressed: () => load(null),
                child: Text('$error · 重试'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 48),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButton<String>(
                        value: id,
                        isExpanded: true,
                        menuMaxHeight: 390,
                        items: [
                          for (final e in names!)
                            DropdownMenuItem(
                              value: e['id'] as String,
                              child: Text(e['name'] as String),
                            ),
                        ],
                        onChanged: load,
                      ),
                    ),
                    TextButton(
                      onPressed: () => open(id!),
                      child: const Text('打开词条'),
                    ),
                  ],
                ),
                if (edges.isNotEmpty) ...[
                  OrbitMap(
                    relic: Relic.books,
                    seed: id!.hashCode,
                    nodes: [
                      for (final e in edges.take(6))
                        (
                          name: e['name'] as String,
                          weight: 2,
                          tint: e['from_id'] == id
                              ? DreamColors.moon
                              : DreamColors.gold,
                        ),
                    ],
                    onTap: (i) => load(edges[i]['id'] as String),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '以「$title」为中心 · ${edges.length} 条关联',
                    style: DreamType.section,
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '点星球切换中心，横滑旋转。青色为出向，金色为入向。图中最多显示六条，完整关系列在下方。',
                    style: DreamType.small,
                  ),
                  for (final e in edges)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        e['from_id'] == id
                            ? '$title → ${e["name"]}'
                            : '${e["name"]} → $title',
                      ),
                      subtitle: Text(
                        [
                          switch (e['relation']) {
                            'synonym' => '近义',
                            'broader' => '上位主题',
                            'appears_in' => '共同出现',
                            'discusses' => '相关讨论',
                            _ => '对照',
                          },
                          e['rationale'] ?? '编辑关联',
                        ].join(' · '),
                      ),
                      onTap: () => load(e['id'] as String),
                      trailing: IconButton(
                        tooltip: '查看资料',
                        onPressed: () => e['card_id'] == null
                            ? open(e['id'] as String)
                            : Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => KnowledgeCardPage(
                                    cardId: e['card_id'] as String,
                                  ),
                                ),
                              ),
                        icon: const Icon(Icons.menu_book_outlined),
                      ),
                    ),
                ] else
                  const Text('此词条还没有已整理的关联，可直接打开词条，或切换其他意象。'),
                const Text(
                  '这些关系用于查找资料，不表示因果或对个人经历的判断。',
                  style: DreamType.small,
                ),
              ],
            ),
    );
  }
}
