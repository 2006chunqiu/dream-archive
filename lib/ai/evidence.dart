import 'dart:async';

import '../core/models.dart';
import '../data/db.dart';
import '../data/symbol_repository.dart';

/// 证据取证（§七 流程二：SQL 生成次数、样本量和日期范围；
/// 按意象关联取证，语义排序只调整候选顺序；默认取最多 5 条必要片段）。
class EvidenceService {
  EvidenceService(this.db, this.symbols);
  final DreamDb db;
  final SymbolRepository symbols;

  static const int maxSpans = 5;

  /// 为一个词条取证：每场有效梦至少一条片段，来源为已确认文本或追问答案。
  /// 示例梦与未确认草稿被排除；至少两场不同的梦才支持跨梦观察。
  Future<List<EvidenceSpan>> forSymbol(
    int symbolId, {
    int limit = maxSpans,
  }) async {
    final rows = await db.query(
      '''
SELECT ds.dream_id, ds.evidence_quote, d.revision, d.night_date, d.title,
       COALESCE(d.transcript_clean, d.transcript_raw, '') AS body,
       d.recorded_at
FROM dream_symbols ds JOIN dreams d ON d.id = ds.dream_id
WHERE ds.symbol_id = ? AND d.status = 'ready' AND d.is_sample = 0
ORDER BY d.recorded_at DESC
LIMIT ?''',
      [symbolId, limit * 2],
    );

    final spans = <EvidenceSpan>[];
    final usedDreams = <int>{};
    for (final r in rows) {
      if (spans.length >= limit) break;
      final dreamId = (r['dream_id'] as num).toInt();
      if (usedDreams.contains(dreamId)) continue;
      usedDreams.add(dreamId);
      final body = (r['body'] as String?) ?? '';
      var quote = (r['evidence_quote'] as String?)?.trim();
      // V-EVID-1：依据片段必须来自已确认文本；找不到时退回到包含意象名的原文句子。
      if (quote == null || quote.isEmpty || !body.contains(quote)) {
        quote = _sentenceContaining(body, r['title'] as String? ?? '');
        if (quote != null && !body.contains(quote)) quote = null;
        quote ??= _clip(body, 60);
      }
      spans.add(
        EvidenceSpan(
          id: 'E${spans.length + 1}',
          dreamId: dreamId,
          revision: (r['revision'] as num?)?.toInt() ?? 1,
          field: EvidenceField.transcriptClean,
          text: quote,
          occurredAt: r['night_date'] as String?,
          title: r['title'] as String?,
        ),
      );
    }
    // 追问答案作为补充证据（会保留原文，可追溯）。
    if (spans.length < limit) {
      final answers = await db.query(
        '''
SELECT f.id, f.dream_id, f.answer, d.revision, d.night_date, d.title
FROM followups f JOIN dream_symbols ds ON ds.dream_id = f.dream_id
JOIN dreams d ON d.id = f.dream_id
WHERE ds.symbol_id = ? AND d.status = 'ready' AND d.is_sample = 0
  AND f.answer IS NOT NULL AND length(f.answer) > 0
ORDER BY f.asked_at DESC LIMIT ?''',
        [symbolId, limit],
      );
      for (final a in answers) {
        if (spans.length >= limit) break;
        spans.add(
          EvidenceSpan(
            id: 'E${spans.length + 1}',
            dreamId: (a['dream_id'] as num).toInt(),
            revision: (a['revision'] as num?)?.toInt() ?? 1,
            field: EvidenceField.followupAnswer,
            text: (a['answer'] as String),
            occurredAt: a['night_date'] as String?,
            title: a['title'] as String?,
            sourceRef: (a['id'] as num).toInt(),
          ),
        );
      }
    }
    return spans;
  }

  /// 为一场梦取证（多视角观察用）。
  Future<List<EvidenceSpan>> forDream(int dreamId) async {
    final rows = await db.query(
      "SELECT * FROM dreams WHERE id = ? AND status = 'ready'",
      [dreamId],
    );
    if (rows.isEmpty) return const [];
    final d = rows.first;
    final body =
        ((d['transcript_clean'] ?? d['transcript_raw']) as String? ?? '')
            .trim();
    final spans = <EvidenceSpan>[];
    final sentences = _splitSentences(body);
    for (final s in sentences.take(maxSpans)) {
      spans.add(
        EvidenceSpan(
          id: 'E${spans.length + 1}',
          dreamId: dreamId,
          revision: (d['revision'] as num?)?.toInt() ?? 1,
          field: EvidenceField.transcriptClean,
          text: s,
          occurredAt: d['night_date'] as String?,
          title: d['title'] as String?,
        ),
      );
    }
    // 睡前上下文（用户授权时附上，§七）
    final pre = await db.query(
      'SELECT * FROM pre_sleep_logs WHERE log_date = ?',
      [d['night_date']],
    );
    if (pre.isNotEmpty) {
      final p = pre.first;
      final parts = <String>[];
      if (p['day_residue'] != null) parts.add('白天残留：${p['day_residue']}');
      if (p['stress'] != null) parts.add('压力：${p['stress']}/5');
      if (p['caffeine'] != null) parts.add('咖啡：${p['caffeine']}');
      if (p['exercise'] != null) parts.add('运动：${p['exercise']}');
      if (parts.isNotEmpty) {
        spans.add(
          EvidenceSpan(
            id: 'E${spans.length + 1}',
            dreamId: dreamId,
            revision: (d['revision'] as num?)?.toInt() ?? 1,
            field: EvidenceField.preSleep,
            text: parts.join('；'),
            occurredAt: d['night_date'] as String?,
            title: d['title'] as String?,
          ),
        );
      }
    }
    return spans;
  }

  /// 编号化片段（模型只接收编号后的片段）。
  static String renderForModel(List<EvidenceSpan> spans) =>
      spans.map((e) => '[${e.id}] ${e.text.replaceAll('\n', ' ')}').join('\n');

  /// 校核某条已保存观察的引用是否仍与当前数据一致（T09）。
  Future<({bool ok, String? reason})> verifySaved(Interpretation interp) async {
    for (final e in interp.evidence) {
      final rows = await db.query(
        'SELECT revision, COALESCE(transcript_clean, transcript_raw, \'\') AS body '
        'FROM dreams WHERE id = ?',
        [e.dreamId],
      );
      if (rows.isEmpty) {
        return (ok: false, reason: 'V-OBS-7 源梦已删除');
      }
      final rev = (rows.first['revision'] as num).toInt();
      if (rev != e.revision) {
        return (ok: false, reason: 'V-OBS-8 源梦已更新，旧引用失效');
      }
      final body = rows.first['body'] as String? ?? '';
      if (!body.contains(e.text) &&
          !e.text.startsWith('白天残留') &&
          !e.text.startsWith('压力') &&
          !e.text.startsWith('咖啡') &&
          !e.text.startsWith('运动')) {
        return (ok: false, reason: 'V-OBS-9 原话未在当前文本中找到');
      }
    }
    return (ok: true, reason: null);
  }

  static String? _sentenceContaining(String body, String keyword) {
    if (keyword.isEmpty) return null;
    for (final s in _splitSentences(body)) {
      if (s.contains(keyword)) return s;
    }
    return null;
  }

  static List<String> _splitSentences(String body) {
    final parts = body
        .split(RegExp(r'[。！？!?；;\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return parts.isEmpty && body.trim().isNotEmpty ? [body.trim()] : parts;
  }

  static String _clip(String s, int max) {
    final t = s.replaceAll('\n', ' ').trim();
    return t.length <= max ? t : '${t.substring(0, max)}…';
  }
}
