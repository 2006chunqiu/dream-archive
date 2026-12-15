import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/app_info.dart';
import 'installed_version.dart';

/// 服务器上 latest.json 的内容。
class UpdateInfo {
  UpdateInfo({
    required this.versionCode,
    required this.versionName,
    required this.url,
    this.notes = '',
    this.size = 0,
    this.sha256 = '',
  });

  final int versionCode;
  final String versionName;

  /// APK 下载地址（可被浏览器直接下载）。
  final String url;
  final String notes;

  /// APK 字节数，用于在提示里显示大小；0 表示未知。
  final int size;

  /// 安装包的 SHA-256（文档要求下载页显示校验值，便于用户确认装的是哪一版）。
  final String sha256;

  static UpdateInfo? tryParse(String raw) {
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return null;
      final code = data['versionCode'];
      final name = data['versionName'];
      final url = data['url'];
      if (code is! num || name is! String || url is! String) return null;
      if (url.isEmpty) return null;
      return UpdateInfo(
        versionCode: code.toInt(),
        versionName: name,
        url: url,
        notes: (data['notes'] as String?) ?? '',
        size: (data['size'] as num?)?.toInt() ?? 0,
        sha256: (data['sha256'] as String?) ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  String get sizeText {
    if (size <= 0) return '';
    final mb = size / 1024 / 1024;
    return '${mb.toStringAsFixed(1)} MB';
  }
}

/// 版本检查结果。
class UpdateCheckResult {
  UpdateCheckResult({
    this.info,
    this.error,
    required this.currentCode,
    required this.currentName,
  });

  final UpdateInfo? info;
  final String? error;

  /// 本地**实际安装**的版本（从系统读取，避免编译期常量未同步导致的误判）。
  final int currentCode;
  final String currentName;

  bool get hasUpdate => info != null && info!.versionCode > currentCode;
  bool get failed => error != null;
}

/// 检查更新。
///
/// 设计约定（与文档「单机优先」一致）：
/// - 只在用户主动点击时或启动后静默尝试一次，**不阻塞启动**；
/// - 任何失败都静默降级为“无更新”，绝不打断记梦流程；
/// - 不发送任何用户数据，只 GET 一个静态 JSON。
class UpdateService {
  UpdateService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const Duration _timeout = Duration(seconds: 6);

  bool get enabled => AppInfo.updateUrl.isNotEmpty;

  Future<UpdateCheckResult> check() async {
    final installed = await InstalledVersion.read();
    final current = installed.versionCode;
    final currentName = installed.versionName;
    if (!enabled) {
      return UpdateCheckResult(
        currentCode: current,
        currentName: currentName,
        error: '未配置更新地址',
      );
    }
    try {
      final resp = await _client
          .get(
            Uri.parse(AppInfo.updateUrl),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(_timeout);
      if (resp.statusCode != 200) {
        return UpdateCheckResult(
          currentCode: current,
          currentName: currentName,
          error: '服务器返回 ${resp.statusCode}',
        );
      }
      final info = UpdateInfo.tryParse(utf8.decode(resp.bodyBytes));
      if (info == null) {
        return UpdateCheckResult(
          currentCode: current,
          currentName: currentName,
          error: '更新信息格式不正确',
        );
      }
      return UpdateCheckResult(
        currentCode: current,
        currentName: currentName,
        info: info,
      );
    } on SocketException {
      return UpdateCheckResult(
        currentCode: current,
        currentName: currentName,
        error: '网络不可用',
      );
    } catch (e) {
      return UpdateCheckResult(
        currentCode: current,
        currentName: currentName,
        error: '$e',
      );
    }
  }

  void dispose() => _client.close();
}
