/// 固定错误码（§六 ai_call_logs：固定错误码，原始响应不写日志）
enum AiErrorCode {
  notConfigured,
  unauthorized,
  revoked,
  rateLimited,
  quota,
  timeout,
  network,
  badResponse,
  invalidSchema,
  safetyBlocked,
  cancelled,
  unknown;

  String get code => name;
}

class AiException implements Exception {
  AiException(this.code, {this.detail, this.status});
  final AiErrorCode code;
  final String? detail;
  final int? status;

  /// 是否可自动重试（瞬态错误退避，每阶段最多自动尝试 3 次）。
  bool get isTransient =>
      code == AiErrorCode.network ||
      code == AiErrorCode.timeout ||
      code == AiErrorCode.rateLimited ||
      (status != null && status! >= 500);

  /// 需要暂停、显示原因、等待用户处理（授权/密钥/额度）。
  bool get needsUserAction =>
      code == AiErrorCode.notConfigured ||
      code == AiErrorCode.unauthorized ||
      code == AiErrorCode.quota ||
      code == AiErrorCode.revoked;

  String get pausedReason => switch (code) {
    AiErrorCode.notConfigured => 'unauthorized',
    AiErrorCode.unauthorized => 'key_invalid',
    AiErrorCode.quota => 'quota',
    AiErrorCode.revoked => 'unauthorized',
    _ => 'error',
  };

  @override
  String toString() =>
      'AiException(${code.name}${status == null ? '' : ', $status'})';
}
