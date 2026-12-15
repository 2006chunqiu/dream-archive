import 'dart:math' as math;

import '../core/models.dart';
import 'kb_database.dart';

typedef Match = ({Dream dream, double score, String reason});

/// Local sparse concept vector. Aliases come from the installed, versioned snapshot.
class Retrieval {
  Retrieval(this.aliases);
  final Map<String, Set<String>> aliases;
  static Future<Retrieval> load(KbDatabase db) async {
    final terms = <String, Set<String>>{};
    final rows = await db.query(
      'SELECT k.name,a.alias FROM kb_concepts k JOIN kb_aliases a ON k.id=a.concept_id',
    );
    for (final r in rows) {
      final name = r['name'] as String;
      (terms[name] ??= {name}).add((r['alias'] as String).toLowerCase());
    }
    return Retrieval(terms);
  }

  Set<String> terms(String raw) {
    final t = raw.toLowerCase();
    return {
      for (final e in aliases.entries)
        if (e.value.any((alias) => alias.isNotEmpty && t.contains(alias)))
          e.key,
    };
  }

  static Set<String> _grams(String raw) {
    final t = raw.toLowerCase().replaceAll(RegExp(r'[，。、！？\s]'), '');
    return {for (int i = 0; i + 1 < t.length; i++) t.substring(i, i + 2)};
  }

  List<Match> rank(String raw, List<Dream> items, {Set<int> exact = const {}}) {
    final q = raw.trim().toLowerCase();
    if (q.isEmpty) return [];
    final concepts = terms(q);
    final grams = _grams(q);
    final out = <Match>[];
    for (final d in items) {
      if (d.status != DreamStatus.ready) continue;
      final t = '${d.title ?? ''} ${d.text} ${d.summary ?? ''}'.toLowerCase();
      final direct = exact.contains(d.id) || t.contains(q);
      final tags = terms(t);
      final shared = concepts.intersection(tags);
      final related = shared.isEmpty
          ? 0.0
          : shared.length / math.sqrt(concepts.length * tags.length);
      final common = grams.isEmpty
          ? 0.0
          : grams.where(t.contains).length / grams.length;
      if (!direct && shared.isEmpty && (common < .4 || grams.length < 3))
        continue;
      out.add((
        dream: d,
        score: (direct ? 1.0 : 0) + .65 * related + .35 * common,
        reason: direct
            ? '原文或标签匹配'
            : shared.isEmpty
            ? '相近措辞'
            : '共同意象 · ${shared.take(3).join("、")}',
      ));
    }
    out.sort((a, b) {
      final c = b.score.compareTo(a.score);
      return c != 0 ? c : b.dream.id.compareTo(a.dream.id);
    });
    return out;
  }

  static String excerpt(Dream d) =>
      String.fromCharCodes(d.text.runes.take(180));
  static double cosine(List<double> a, List<double> b) {
    if (a.isEmpty || a.length != b.length) throw const FormatException('维度不匹配');
    double xy = 0, xx = 0, yy = 0;
    for (int i = 0; i < a.length; i++) {
      xy += a[i] * b[i];
      xx += a[i] * a[i];
      yy += b[i] * b[i];
    }
    final s = xy / math.sqrt(xx * yy);
    if (!s.isFinite) throw const FormatException('无效向量');
    return s.clamp(-1.0, 1.0);
  }

  static Future<List<Match>> rerank(
    String query,
    List<Match> hits,
    Future<List<double>> Function(String) embed,
  ) async {
    final first = hits
        .take(8)
        .where((e) => !e.dream.isSample && e.dream.text.isNotEmpty)
        .toList();
    if (first.isEmpty) return hits;
    final q = await embed(query);
    final result = <Match>[];
    for (final h in first) {
      final s = cosine(q, await embed(excerpt(h.dream)));
      result.add((
        dream: h.dream,
        score: .35 * h.score + .65 * s,
        reason: '向量相似度 ${s.toStringAsFixed(2)} · ${h.reason}',
      ));
    }
    result.sort((a, b) => b.score.compareTo(a.score));
    return [...result, ...hits.where((e) => !first.contains(e))];
  }
}
