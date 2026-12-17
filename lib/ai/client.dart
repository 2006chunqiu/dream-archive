import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/io_client.dart';

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'connectivity.dart';
import 'errors.dart';
import 'probe_audio.dart';

/// 服务配置（设置页写入 app_settings，密钥写入安全存储）
class ServiceConfig {
  static const experience = ServiceConfig(
    provider: 'experience',
    baseUrl: 'https://218.197.118.44/dream-api/v1',
    chatModel: 'deepseek-flash',
    embeddingModel: '',
    asrModel: 'FunAudioLLM/SenseVoiceSmall',
  );
  bool get isExperience => provider == 'experience';

  const ServiceConfig({
    required this.provider,
    required this.baseUrl,
    required this.chatModel,
    required this.embeddingModel,
    required this.asrModel,
    this.asrBaseUrl,
  });

  /// 文本服务（对话、结构化、解读）的提供方。
  final String provider;
  final String baseUrl;
  final String chatModel;
  final String embeddingModel;

  /// 语音转写模型名。
  final String asrModel;

  /// 语音服务地址。为空时复用 [baseUrl]（单厂商配置）。
  ///
  /// DeepSeek 没有 /audio/transcriptions，转写需要另一家（如硅基流动），
  /// 因此单独保存地址，两者可以指向不同服务商。
  final String? asrBaseUrl;

  /// 转写实际使用的地址。
  String get effectiveAsrBaseUrl {
    final own = (asrBaseUrl ?? '').trim();
    return own.isNotEmpty ? own : baseUrl;
  }

  /// 是否配置了可用的语音转写服务。
  bool get hasAsr =>
      provider != 'none' &&
      asrModel.trim().isNotEmpty &&
      isServiceUrl(effectiveAsrBaseUrl);

  bool get isConfigured => provider != 'none' && isServiceUrl(baseUrl);

  static bool isServiceUrl(String value) {
    final url = Uri.tryParse(value.trim());
    if (url == null ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment) {
      return false;
    }
    const localHosts = {'localhost', '127.0.0.1', '::1', '10.0.2.2'};
    return url.scheme == 'https' ||
        (url.scheme == 'http' && localHosts.contains(url.host));
  }

  static bool sameOrigin(String a, String b) =>
      isServiceUrl(a) &&
      isServiceUrl(b) &&
      Uri.parse(a.trim()).origin == Uri.parse(b.trim()).origin;

  String? resolveAsrKey(String? asrKey, String? textKey) {
    final own = asrKey?.trim();
    if (own != null && own.isNotEmpty) return own;
    return sameOrigin(baseUrl, effectiveAsrBaseUrl) ? textKey : null;
  }

  String get label => switch (provider) {
    'experience' => '开发者免费体验',
    'trial' => '自建体验码网关',
    'mock' => '离线模拟服务（本机）',
    'deepseek' => 'DeepSeek',
    'openai-compatible' => 'OpenAI 兼容服务',
    'none' => '未配置',
    _ => provider,
  };

  /// 服务对外声明的出站字段摘要（设置页“出站提示”展示用）。
  Map<String, String> get outboundSummary => {
    'chat': '/chat/completions · model=${chatModel.trim()}',
    'asr': '/audio/transcriptions · model=${asrModel.trim()}',
    'embed': '/embeddings · model=${embeddingModel.trim()}',
  };

  ServiceConfig copyWith({
    String? provider,
    String? baseUrl,
    String? asrBaseUrl,
    String? chatModel,
    String? embeddingModel,
    String? asrModel,
  }) => ServiceConfig(
    provider: provider ?? this.provider,
    baseUrl: baseUrl ?? this.baseUrl,
    asrBaseUrl: asrBaseUrl ?? this.asrBaseUrl,
    chatModel: chatModel ?? this.chatModel,
    embeddingModel: embeddingModel ?? this.embeddingModel,
    asrModel: asrModel ?? this.asrModel,
  );

  Map<String, dynamic> toJson() => {
    'provider': provider,
    'base_url': baseUrl,
    'chat_model': chatModel,
    'embedding_model': embeddingModel,
    'asr_model': asrModel,
    'asr_base_url': asrBaseUrl,
  };
}

/// 转写结果（带分段置信度时保留）
class AsrSegment {
  AsrSegment({required this.text, this.confidence});
  final String text;
  final double? confidence;
}

class AsrResult {
  AsrResult({required this.text, this.segments = const [], this.durationMs});

  /// 服务原文（写入 transcript_raw）。
  final String text;
  final List<AsrSegment> segments;
  final int? durationMs;

  bool get isEmpty => text.trim().isEmpty;

  /// 低置信片段（服务返回置信度时）：把低置信分段映射为校订文本上的 [start,end)。
  List<({int start, int end})> lowConfidenceSpans({double threshold = 0.6}) {
    final spans = <({int start, int end})>[];
    if (segments.isEmpty) return spans;
    var cursor = 0;
    for (final seg in segments) {
      final trimmed = seg.text.trim();
      if (trimmed.isEmpty) continue;
      final idx = text.indexOf(trimmed, cursor);
      if (idx < 0) continue;
      final start = idx;
      final end = start + trimmed.length;
      cursor = end;
      final conf = seg.confidence;
      if (conf != null && conf < threshold && end > start) {
        spans.add((start: start, end: end));
      }
    }
    return spans;
  }
}

/// 独立服务适配器（§八）：R1 只接一家 ASR 和一家文本服务。
/// 默认对接 OpenAI 兼容的 /chat/completions 与 /audio/transcriptions，
/// 因此可与 DeepSeek、自建网关或本仓库附带的离线模拟服务配合使用。
class AiClient {
  AiClient({http.Client? client, this.onCall, this.authorize, this.protect})
    : _client = client ?? http.Client();

  final http.Client _client;
  final Future<bool> Function(String scope, ServiceConfig cfg)? authorize;
  final Future<String> Function(String text)? protect;
  Future<void> _check(String scope, ServiceConfig cfg) async {
    if (authorize != null && !await authorize!(scope, cfg)) {
      throw AiException(AiErrorCode.revoked);
    }
  }

  /// 每次调用的技术元数据回调（写入 ai_call_logs，不含原文）。
  final void Function({
    required String feature,
    required String? model,
    required int durationMs,
    required String status,
    String? errorCode,
  })?
  onCall;

  Future<T> _track<T>(
    String feature,
    String? model,
    Future<T> Function() action,
  ) async {
    final sw = Stopwatch()..start();
    try {
      final r = await action();
      onCall?.call(
        feature: feature,
        model: model,
        durationMs: sw.elapsedMilliseconds,
        status: 'ok',
      );
      return r;
    } on AiException catch (e) {
      onCall?.call(
        feature: feature,
        model: model,
        durationMs: sw.elapsedMilliseconds,
        status: 'error',
        errorCode: e.code.code,
      );
      rethrow;
    }
  }

  Map<String, String> _headers(String? apiKey) => {
    'Content-Type': 'application/json',
    if (apiKey != null && apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
  };

  Uri _endpoint(ServiceConfig cfg, String path) {
    final base = cfg.baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    return Uri.parse('$base$path');
  }

  /// 语音转写专用地址：可能与文本服务是不同的厂商。
  Uri _asrEndpoint(ServiceConfig cfg, String path) {
    final base = cfg.effectiveAsrBaseUrl.trim().replaceFirst(
      RegExp(r'/+$'),
      '',
    );
    return Uri.parse('$base$path');
  }

  // This dedicated trust store applies only to our three fixed URLs.
  // No token or self-supplied key can cross between the two transports.
  Future<http.Response> _dispatch(
    http.BaseRequest request,
    Duration timeout,
    ServiceConfig cfg,
  ) async {
    request.followRedirects = false;
    final auth = request.headers['Authorization'] ?? '';
    final base = ServiceConfig.experience.baseUrl;
    final install = RegExp(r'^Bearer da1_[a-f0-9]{64}$').hasMatch(auth);
    if (!cfg.isExperience) {
      if (install || request.url.origin == Uri.parse(base).origin)
        throw AiException(AiErrorCode.revoked);
      return _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    }
    if (!install ||
        cfg.baseUrl != base ||
        cfg.effectiveAsrBaseUrl != base ||
        !{
          '$base/chat/completions',
          '$base/audio/transcriptions',
          '$base/quota',
        }.contains(request.url.toString())) {
      throw AiException(AiErrorCode.revoked);
    }
    final asset = await rootBundle.load('assets/dream-gateway.pem');
    final context = SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(
        asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes),
      );
    final transport = IOClient(
      HttpClient(context: context)
        ..connectionTimeout = const Duration(seconds: 12),
    );
    try {
      return await transport
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } finally {
      transport.close();
    }
  }

  /// An explicit, non-billable balance check. No dream, audio or archive data.
  Future<({int text, int audio, String day})> experienceQuota(
    String token,
  ) async {
    const cfg = ServiceConfig.experience;
    final req = http.Request('POST', _endpoint(cfg, '/quota'))
      ..headers.addAll(_headers(token));
    final resp = await _dispatch(req, const Duration(seconds: 15), cfg);
    _ensureOk(resp);
    final obj = jsonDecode(utf8.decode(resp.bodyBytes));
    return (
      text: obj['text'] as int,
      audio: obj['audio'] as int,
      day: obj['day'] as String,
    );
  }

  Future<http.Response> _send(
    http.BaseRequest request,
    Duration timeout,
    ServiceConfig cfg, {
    String scope = 'text',
  }) async {
    await _check(scope, cfg);
    try {
      final response = await _dispatch(request, timeout, cfg);
      await _check(scope, cfg);
      return response;
    } on AiException {
      rethrow;
    } on TimeoutException {
      throw AiException(AiErrorCode.timeout);
    } catch (e) {
      throw AiException(AiErrorCode.network, detail: e.runtimeType.toString());
    }
  }

  // ---------------------------------------------------------------------------
  // 文本：结构化抽取 / 观察 / 分类
  // ---------------------------------------------------------------------------

  Future<String> chat({
    required ServiceConfig cfg,
    required String? apiKey,
    required String system,
    required String user,
    String feature = 'chat',
    double temperature = 0.3,
    int maxTokens = 1200,
  }) async {
    if (!cfg.isConfigured) throw AiException(AiErrorCode.notConfigured);
    if (apiKey == null || apiKey.trim().isEmpty) {
      if (cfg.provider != 'mock') throw AiException(AiErrorCode.unauthorized);
    }
    return _track(feature, cfg.chatModel, () async {
      // The official Flash endpoint can spend the entire short response budget
      // reasoning. Other OpenAI-compatible endpoints must not receive these flags.
      final flash =
          Uri.parse(cfg.baseUrl.trim()).host == 'api.deepseek.com' &&
          cfg.chatModel.trim() == 'deepseek-flash';
      final reading =
          feature == 'reading_check' || feature == 'personal_reading';
      final body = jsonEncode({
        'model': cfg.chatModel.trim(),
        if (flash) 'thinking': {'type': 'disabled'},
        if ((flash || cfg.provider == 'trial') && reading)
          'response_format': {'type': 'json_object'},
        'temperature': temperature,
        'max_tokens': maxTokens,
        'messages': [
          {'role': 'system', 'content': system},
          {
            'role': 'user',
            'content':
                protect != null &&
                    feature != 'extract' &&
                    feature != 'verify' &&
                    feature != 'knowledge_interpretation' &&
                    feature != 'personal_reading' &&
                    feature != 'reading_check' &&
                    feature != 'compare'
                ? await protect!(user)
                : user,
          },
        ],
      });
      final req = http.Request('POST', _endpoint(cfg, '/chat/completions'))
        ..headers.addAll(_headers(apiKey))
        ..body = body;
      if (cfg.isExperience) req.headers['X-Dream-Op'] = feature;
      final resp = await _send(req, const Duration(seconds: 60), cfg);
      _ensureOk(resp);
      try {
        final j =
            jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
        final choices = j['choices'] as List;
        final msg =
            (choices.first as Map<String, dynamic>)['message']
                as Map<String, dynamic>;
        return (msg['content'] ?? '').toString();
      } catch (_) {
        throw AiException(AiErrorCode.badResponse);
      }
    });
  }

  /// 语音转写（multipart /audio/transcriptions）
  Future<AsrResult> transcribe({
    required ServiceConfig cfg,
    required String? apiKey,
    required Uint8List audio,
    required String filename,
    String? language,
    String? prompt,
  }) async {
    if (!cfg.hasAsr) throw AiException(AiErrorCode.notConfigured);
    if (apiKey == null || apiKey.trim().isEmpty) {
      if (cfg.provider != 'mock') throw AiException(AiErrorCode.unauthorized);
    }
    if (cfg.isExperience && audio.length > 1048576)
      throw AiException(AiErrorCode.badResponse, status: 413);
    return _track('asr', cfg.asrModel, () async {
      final req = http.MultipartRequest(
        'POST',
        _asrEndpoint(cfg, '/audio/transcriptions'),
      );
      if (apiKey != null && apiKey.isNotEmpty) {
        req.headers['Authorization'] = 'Bearer $apiKey';
      }
      req.fields['model'] = cfg.asrModel;
      // 请求分段与时间戳，以便服务返回置信度时标出低置信段。
      req.fields['response_format'] = 'verbose_json';
      req.fields['timestamp_granularities[]'] = 'segment';
      if (language != null) req.fields['language'] = language;
      if (prompt != null && prompt.isNotEmpty) req.fields['prompt'] = prompt;
      req.files.add(
        http.MultipartFile.fromBytes('file', audio, filename: filename),
      );
      final resp = await _send(
        req,
        const Duration(seconds: 120),
        cfg,
        scope: 'asr',
      );
      _ensureOk(resp);
      try {
        final j = jsonDecode(utf8.decode(resp.bodyBytes));
        if (j is List) {
          // 某些服务直接返回分段数组
          final segs = j
              .whereType<Map<String, dynamic>>()
              .map(
                (s) => AsrSegment(
                  text: (s['text'] ?? '').toString(),
                  confidence: (s['confidence'] as num?)?.toDouble(),
                ),
              )
              .toList();
          return AsrResult(
            text: segs.map((s) => s.text).join(),
            segments: segs,
          );
        }
        final m = j as Map<String, dynamic>;
        final segs = ((m['segments'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map((s) {
              final conf = (s['confidence'] as num?)?.toDouble();
              final logprob = (s['avg_logprob'] as num?)?.toDouble();
              return AsrSegment(
                text: (s['text'] ?? '').toString(),
                confidence:
                    conf ??
                    (logprob == null ? null : _logprobToConfidence(logprob)),
              );
            })
            .toList();
        final fullText = m['text'] is String
            ? (m['text'] as String).trim()
            : '';
        return AsrResult(
          text: fullText.isEmpty
              ? segs.map((s) => s.text).join().trim()
              : fullText,
          segments: segs,
          durationMs: ((m['duration'] as num?)?.toDouble() ?? 0) > 0
              ? ((m['duration'] as num).toDouble() * 1000).round()
              : null,
        );
      } catch (_) {
        throw AiException(AiErrorCode.badResponse);
      }
    });
  }

  static double _logprobToConfidence(double avgLogprob) {
    return math.exp(avgLogprob).clamp(0.0, 1.0);
  }

  /// 向量化（R2 语义检索用；失败退回关键词）
  Future<List<double>> embed({
    required ServiceConfig cfg,
    required String? apiKey,
    required String text,
  }) async {
    if (!cfg.isConfigured) throw AiException(AiErrorCode.notConfigured);
    return _track('embed', cfg.embeddingModel, () async {
      final request = http.Request('POST', _endpoint(cfg, '/embeddings'))
        ..headers.addAll(_headers(apiKey))
        ..body = jsonEncode({
          'model': cfg.embeddingModel,
          'input': protect == null ? text : await protect!(text),
        });
      final resp = await _send(
        request,
        const Duration(seconds: 30),
        cfg,
        scope: 'embedding',
      );
      _ensureOk(resp);
      try {
        final j =
            jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
        final data = j['data'] as List;
        final emb = (data.first as Map<String, dynamic>)['embedding'] as List;
        return emb.map((e) => (e as num).toDouble()).toList();
      } catch (_) {
        throw AiException(AiErrorCode.badResponse);
      }
    });
  }

  /// 密钥验证（S03 “验证密钥”）
  ///
  /// 注意：这只证明**文本（聊天）端点**可用。语音转写是另一个端点，
  /// 必须用 [testTranscription] 单独验证——文档 U01 明确指出
  /// “兼容接口的聊天请求成功只能证明文本端点可用”。
  Future<bool> verifyKey({
    required ServiceConfig cfg,
    required String? apiKey,
  }) async {
    try {
      final r = await chat(
        cfg: cfg,
        apiKey: apiKey,
        system: '你是连通性检查。只输出 OK。',
        user: 'OK',
        feature: 'verify',
        maxTokens: 8,
      );
      return r.trim().isNotEmpty;
    } on AiException {
      rethrow;
    }
  }

  /// 单独的文本端点测试。
  Future<ConnectivityResult> testText({
    required ServiceConfig cfg,
    required String? apiKey,
  }) async {
    final sw = Stopwatch()..start();
    final endpoint = cfg.isConfigured
        ? _endpoint(cfg, '/chat/completions').toString()
        : '未配置文本端点';
    try {
      await verifyKey(cfg: cfg, apiKey: apiKey);
      return ConnectivityResult.ok(
        endpoint: endpoint,
        model: cfg.chatModel,
        elapsedMs: sw.elapsedMilliseconds,
      );
    } on AiException catch (e) {
      return ConnectivityResult.fail(
        endpoint: endpoint,
        model: cfg.chatModel,
        elapsedMs: sw.elapsedMilliseconds,
        code: e.code,
        detail: e.detail,
        status: e.status,
      );
    } catch (e) {
      return ConnectivityResult.fail(
        endpoint: endpoint,
        model: cfg.chatModel,
        elapsedMs: sw.elapsedMilliseconds,
        code: AiErrorCode.network,
        detail: e.runtimeType.toString(),
      );
    }
  }

  /// 单独的转写端点测试（U01）。
  ///
  /// 使用内置的虚构短音频发起一次真实请求，验证语音端点、模型与密钥是否匹配。
  /// 不发送任何用户录音。
  Future<ConnectivityResult> testTranscription({
    required ServiceConfig cfg,
    required String? apiKey,
  }) async {
    final sw = Stopwatch()..start();
    final endpoint = cfg.hasAsr
        ? _asrEndpoint(cfg, '/audio/transcriptions').toString()
        : '未配置语音端点';
    try {
      await transcribe(
        cfg: cfg,
        apiKey: apiKey,
        audio: buildProbeAudio(),
        filename: 'probe.wav',
        language: 'zh',
      );
      return ConnectivityResult.ok(
        endpoint: endpoint,
        model: cfg.asrModel,
        elapsedMs: sw.elapsedMilliseconds,
      );
    } on AiException catch (e) {
      return ConnectivityResult.fail(
        endpoint: endpoint,
        model: cfg.asrModel,
        elapsedMs: sw.elapsedMilliseconds,
        code: e.code,
        detail: e.detail,
        status: e.status,
      );
    } catch (e) {
      return ConnectivityResult.fail(
        endpoint: endpoint,
        model: cfg.asrModel,
        elapsedMs: sw.elapsedMilliseconds,
        code: AiErrorCode.network,
        detail: e.runtimeType.toString(),
      );
    }
  }

  void _ensureOk(http.Response resp) {
    if (resp.statusCode >= 200 && resp.statusCode < 300) return;
    switch (resp.statusCode) {
      case 401:
        throw AiException(AiErrorCode.unauthorized, status: 401);
      case 403:
        throw AiException(AiErrorCode.revoked, status: 403);
      case 402:
        throw AiException(AiErrorCode.quota, status: 402);
      case 429:
        // 限流（RATE_LIMIT）与额度用尽（INSUFFICIENT_QUOTA）区分
        final body = resp.body.toLowerCase();
        if (body.contains('insufficient') || body.contains('quota')) {
          throw AiException(AiErrorCode.quota, status: 429);
        }
        throw AiException(AiErrorCode.rateLimited, status: 429);
      case 408:
      case 504:
        throw AiException(AiErrorCode.timeout, status: resp.statusCode);
      default:
        if (resp.statusCode >= 500) {
          throw AiException(AiErrorCode.network, status: resp.statusCode);
        }
        throw AiException(AiErrorCode.badResponse, status: resp.statusCode);
    }
  }
}
