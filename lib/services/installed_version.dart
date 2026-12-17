import 'dart:io';

import 'package:flutter/services.dart';

/// 读取系统里**实际安装**的版本号。
///
/// `AppInfo.version` 是编译期常量，如果打包时忘了同步就会和后装上的版本不一致
/// （例如 0.2.2 的包里常量还是 0.2.1）。这里通过 PackageManager 读真实值，
/// 用于「检查更新」的比对与展示，避免自我误判。
class InstalledVersion {
  InstalledVersion._(this.versionName, this.versionCode);

  final String versionName;
  final int versionCode;

  static InstalledVersion? _cache;

  static const MethodChannel _channel = MethodChannel(
    'cn.dreamarchive.dream_archive/app_info',
  );

  /// 读取失败时回退到编译期常量。
  static Future<InstalledVersion> read() async {
    final cached = _cache;
    if (cached != null) return cached;
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>('version');
      final code = (map?['versionCode'] as num?)?.toInt();
      final name = map?['versionName'] as String?;
      if (code != null && name != null) {
        final v = InstalledVersion._(name, code);
        _cache = v;
        return v;
      }
    } catch (e) {
      // 平台通道不可用：回退到常量，不阻断流程。
      stderr.writeln('[version] channel failed: $e');
    }
    final fallback = InstalledVersion._(_fallbackName(), _fallbackCode());
    _cache = fallback;
    return fallback;
  }

  static String _fallbackName() => '0.5.4';
  static int _fallbackCode() => 21;
}
