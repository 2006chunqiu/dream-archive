import 'dart:async';
import 'dart:convert';

import '../core/models.dart';
import 'client.dart';
import 'errors.dart';
import 'evidence.dart';
import 'prompts.dart';
import 'safety.dart';
import 'validation.dart';

/// 一次生成的结果：可能是观察、也可能是降级路径。
class ObservationOutcome {
  ObservationOutcome({
    required this.kind,
    this.observations = const [],
    this.evidence = const [],
    this.notice,
    this.attempts = 1,
  });

  /// ok | insufficient | safety | unavailable | refCheckFailed
  final String kind;
  final List<ObservationCandidate> observations;
  final List<EvidenceSpan> evidence;
  final String? notice;
  final int attempts;

  bool get success => kind == 'ok' && observations.isNotEmpty;
}

/// 读梦｜带出处的个人观察（§七 流程二）
///
/// 安全判断 → 本地统计 → 取证 → 证据编号 → 模型草稿 → 核验 → 展示观察及原话
class ObservationService {
  ObservationService(this.client);
  final AiClient client;

  static const String lens = 'personal';

  Future<ObservationOutcome> forSymbol({
    required ServiceConfig cfg,
    required String? apiKey,
    required SymbolStat stat,
    required EvidenceService evidenceService,
  }) async {
    final spans = await evidenceService.forSymbol(stat.symbolId);
    final distinctDreams = spans.map((s) => s.dreamId).toSet().length;

    // 至少两场有效的梦才支持跨梦观察（E14/E15）
    if (distinctDreams < 2) {
      return ObservationOutcome(
        kind: 'insufficient',
        evidence: spans,
        notice: '当前只找到 $distinctDreams 场相关的梦',
      );
    }

    final stats = _statsBlock(stat);
    Object? lastError;
    for (var attempt = 1; attempt <= 2; attempt++) {
      try {
        final raw = await client.chat(
          cfg: cfg,
          apiKey: apiKey,
          system: Prompts.observeSystem,
          feature: 'observation',
          user: '$stats\n\n证据片段：\n${EvidenceService.renderForModel(spans)}',
        );
        final json = extractJsonObject(raw);
        if (json == null) throw AiException(AiErrorCode.invalidSchema);
        final validated = ObservationValidator.validate(json, spans);
        if (validated.value.isEmpty) {
          // 引用有误时丢弃整条观察，再次核验失败则回到统计和来源。
          return ObservationOutcome(
            kind: 'refCheckFailed',
            evidence: spans,
            attempts: attempt,
            notice: validated.dropped.isEmpty
                ? '模型没有给出可核验的观察'
                : validated.dropped.first,
          );
        }
        return ObservationOutcome(
          kind: 'ok',
          observations: validated.value,
          evidence: spans,
          attempts: attempt,
        );
      } on AiException catch (e) {
        lastError = e;
        if (e.code == AiErrorCode.invalidSchema && attempt == 1) continue;
        rethrow;
      } catch (e) {
        lastError = e;
        if (attempt == 1) continue;
      }
    }
    throw lastError is AiException
        ? lastError
        : AiException(AiErrorCode.unknown);
  }

  /// 多视角观察（F3.2，P1）：三种观察角度，各自受证据约束。
  Future<ObservationOutcome> forDream({
    required ServiceConfig cfg,
    required String? apiKey,
    required Dream dream,
    required ObservationLens lens,
    required EvidenceService evidenceService,
  }) async {
    final spans = await evidenceService.forDream(dream.id);
    if (spans.isEmpty) {
      return ObservationOutcome(kind: 'insufficient', evidence: spans);
    }
    final stats =
        '材料：${spans.length} 条片段（同一场梦，编号已给出）\n'
        '统计：这场梦只作为单场材料，不能得出跨梦结论。\n';
    final lensHint = switch (lens) {
      ObservationLens.narrative => '从叙事与情绪的变化角度写个人线索。',
      ObservationLens.personal => '从反复出现的个人意象角度写个人线索。',
      ObservationLens.residue => '从白天残留与睡前上下文的角度写个人线索。',
    };
    final raw = await client.chat(
      cfg: cfg,
      apiKey: apiKey,
      system: Prompts.observeSystem,
      feature: 'observation',
      user:
          '$stats$lensHint\n\n证据片段：\n${EvidenceService.renderForModel(spans)}',
    );
    final json = extractJsonObject(raw);
    if (json == null) throw AiException(AiErrorCode.invalidSchema);
    final validated = ObservationValidator.validate(json, spans);
    return ObservationOutcome(
      kind: validated.value.isEmpty ? 'refCheckFailed' : 'ok',
      observations: validated.value,
      evidence: spans,
    );
  }

  String _statsBlock(SymbolStat stat) {
    final moods = stat.moodCounts.entries
        .take(3)
        .map((e) => '${Mood.fromCode(e.key)?.label ?? e.key} ${e.value} 场')
        .join('、');
    return '词条：${stat.name}（${stat.kindEnum.label}）\n'
        '统计（由代码算好，不要改写或补充）：\n'
        '- 共 ${stat.dreamCount} 场出现，个人梦总数 ${stat.totalDreams} 场\n'
        '- 日期范围：${stat.firstSeen ?? '—'} 至 ${stat.lastSeen ?? '—'}\n'
        '- 常见记录情绪：${moods.isEmpty ? '未记录' : moods}';
  }

  /// 反问式解梦（F3.3）：AI 只提开放式问题。
  Future<List<String>> reflectionQuestions({
    required ServiceConfig cfg,
    required String? apiKey,
    required Dream dream,
  }) async {
    final raw = await client.chat(
      cfg: cfg,
      apiKey: apiKey,
      system: Prompts.followupSystem,
      feature: 'reflection',
      user: '原文：\n${dream.text}',
    );
    final json = extractJsonObject(raw);
    final qs = (json?['questions'] as List?) ?? const [];
    return qs
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .take(2)
        .toList();
  }

  /// 云部分类（可选）：失败返回 unavailable，不等同于 ok。
  Future<SafetyVerdict> classify({
    required ServiceConfig cfg,
    required String? apiKey,
    required String text,
  }) async {
    final snippet = SafetyGateway.minimalSnippet(text);
    try {
      final raw = await client.chat(
        cfg: cfg,
        apiKey: apiKey,
        system: Prompts.classifySystem,
        feature: 'classify',
        user: '片段：\n$snippet',
        maxTokens: 100,
      );
      return SafetyGateway.parseRemote(raw, SafetyLevel.ok.code);
    } on AiException {
      return SafetyVerdict(level: SafetyLevel.unavailable, source: 'remote');
    }
  }
}

/// JSON 解析辅助（供界面层复用）
Map<String, dynamic>? tryDecodeJson(String s) {
  try {
    final v = jsonDecode(s);
    return v is Map<String, dynamic> ? v : null;
  } catch (_) {
    return null;
  }
}
