import 'errors.dart';

/// 单个端点的连通测试结果（U01：转写与文本要分开测）。
class ConnectivityResult {
  ConnectivityResult._({
    required this.ok,
    required this.endpoint,
    required this.model,
    required this.elapsedMs,
    this.code,
    this.detail,
    this.status,
  });

  factory ConnectivityResult.ok({
    required String endpoint,
    required String model,
    required int elapsedMs,
  }) => ConnectivityResult._(
    ok: true,
    endpoint: endpoint,
    model: model,
    elapsedMs: elapsedMs,
  );

  factory ConnectivityResult.fail({
    required String endpoint,
    required String model,
    required int elapsedMs,
    required AiErrorCode code,
    String? detail,
    int? status,
  }) => ConnectivityResult._(
    ok: false,
    endpoint: endpoint,
    model: model,
    elapsedMs: elapsedMs,
    code: code,
    detail: detail,
    status: status,
  );

  final bool ok;

  /// 实际请求的端点（用户可据此确认是否填错地址）。
  final String endpoint;

  /// 使用的模型名。
  final String model;

  final int elapsedMs;
  final AiErrorCode? code;
  final String? detail;
  final int? status;

  /// 错误类型的中文说明（文档要求“展示端点、模型、错误类型与可采取的操作”）。
  String get errorLabel {
    switch (code) {
      case null:
        return '';
      case AiErrorCode.notConfigured:
        return '服务地址或模型未填写';
      case AiErrorCode.unauthorized:
        return '密钥无效或缺少该端点的权限';
      case AiErrorCode.revoked:
        return '密钥已被撤销或无权访问';
      case AiErrorCode.rateLimited:
        return '请求过于频繁';
      case AiErrorCode.quota:
        return '额度不足';
      case AiErrorCode.timeout:
        return '请求超时';
      case AiErrorCode.network:
        return '无法连接到该地址';
      case AiErrorCode.badResponse:
        return '返回格式不是预期的接口格式';
      case AiErrorCode.invalidSchema:
        return '返回内容结构不符合要求';
      case AiErrorCode.safetyBlocked:
        return '内容安全检查未通过';
      case AiErrorCode.cancelled:
        return '已取消';
      case AiErrorCode.unknown:
        return '未知错误';
    }
  }

  /// 可采取的操作建议。
  String get actionHint {
    if (ok) return '该端点可用。';
    switch (code) {
      case AiErrorCode.notConfigured:
        return '请填写完整的服务地址与模型名。';
      case AiErrorCode.unauthorized:
        return '检查密钥是否复制完整；并确认该服务确实开放了语音转写端点（很多服务只开放聊天）。';
      case AiErrorCode.revoked:
        return '在服务商后台重新生成密钥后填写。';
      case AiErrorCode.quota:
      case AiErrorCode.rateLimited:
        return '稍后再试、充值，或先用「试用转写」。';
      case AiErrorCode.timeout:
      case AiErrorCode.network:
        return '检查网络与服务地址（注意是否漏掉 /v1 之类的路径）。';
      case AiErrorCode.badResponse:
        return '该地址可能不是 OpenAI 兼容接口，请核对服务商文档。';
      default:
        return '稍后重试，或更换服务。';
    }
  }
}
