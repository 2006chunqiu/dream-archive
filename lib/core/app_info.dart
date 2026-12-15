/// 应用标识与版本，与 pubspec 的版本保持一致。
class AppInfo {
  AppInfo._();

  static const String name = '梦境档案员';
  static const String version = '0.4.2';
  static const int buildNumber = 16;
  static const int schemaVersion = 3;

  /// Public knowledge snapshot endpoint, configured independently of APK updates.
  static const kbManifestUrl = String.fromEnvironment('KB_MANIFEST_URL');

  /// 本轮迭代标签（§九 四轮迭代）
  static const String round = 'R4 / v0.4.2';

  /// 更新检查地址。为空字符串表示关闭检查。
  ///
  /// 服务器上的 latest.json 形如：
  /// ```json
  /// {"versionCode":4,"versionName":"0.2.2","url":"http://host:8290/apk/xxx.apk",
  ///  "notes":"修复了…","size":70587724}
  /// ```
  /// 可在构建时用 `--dart-define=UPDATE_URL=...` 覆盖。
  static const String updateUrl = String.fromEnvironment(
    'UPDATE_URL',
    defaultValue: 'http://218.197.118.44:8290/dream-archive/latest.json',
  );
}

/// 版本号（导出数据时的版本号，供各页面引用）
const String appVersion = AppInfo.version;
