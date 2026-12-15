import 'dart:convert';

import 'package:flutter/foundation.dart';

/// 应用范围通知（面包屑提示、失败摘要）与跨模块的轻量事件。
class AppEvents {
  final ValueNotifier<AppEvent?> last = ValueNotifier(null);

  void publish(AppEvent e) => last.value = e;

  void info(String message) =>
      publish(AppEvent(message: message, kind: AppEventKind.info));

  void saved(String message) =>
      publish(AppEvent(message: message, kind: AppEventKind.saved));

  void problem(String message) =>
      publish(AppEvent(message: message, kind: AppEventKind.problem));
}

enum AppEventKind { info, saved, problem }

class AppEvent {
  AppEvent({required this.message, required this.kind});
  final String message;
  final AppEventKind kind;
}

/// 简化写入的 JSON 辅助。
Map<String, dynamic>? decodeMap(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    final v = jsonDecode(raw);
    return v is Map<String, dynamic> ? v : null;
  } catch (_) {
    return null;
  }
}

List<T> decodeList<T>(String? raw, T Function(Map<String, dynamic>) fn) {
  if (raw == null || raw.trim().isEmpty) return <T>[];
  try {
    final v = jsonDecode(raw);
    if (v is! List) return <T>[];
    return v.whereType<Map<String, dynamic>>().map(fn).toList();
  } catch (_) {
    return <T>[];
  }
}
