import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 应用私有目录（§八 密钥与文件）
///
/// 数据库、录音和临时预览都放在应用私有目录。
/// 数据库只存相对路径，跨设备恢复时重新拼装。
class AppStorage {
  AppStorage._(this.root);

  final Directory root;

  static Future<AppStorage> open() async {
    final base = await getApplicationSupportDirectory();
    final root = Directory(p.join(base.path, 'dream_archive'));
    if (!await root.exists()) await root.create(recursive: true);
    return AppStorage._(root);
  }

  /// 单元测试 / 桌面调试用：指定一个目录。
  static Future<AppStorage> at(Directory dir) async {
    if (!await dir.exists()) await dir.create(recursive: true);
    return AppStorage._(dir);
  }

  String get dbPath => p.join(root.path, 'dreams.sqlite');

  /// 知识库独立存放：公共内容可整包替换，不与个人梦境数据混在一起。
  String get kbPath => p.join(root.path, 'knowledge.sqlite');

  /// 知识库快照的下载与暂存目录（方案 §十二：先写临时文件再原子切换）。
  Directory get kbDir {
    final d = Directory(p.join(root.path, 'kb'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  Directory get recordingsDir => Directory(p.join(root.path, 'recordings'));
  Directory get imagesDir => Directory(p.join(root.path, 'cards'));
  Directory get incomingDir => Directory(p.join(root.path, 'incoming'));
  Directory get exportDir => Directory(p.join(root.path, 'exports'));

  Future<void> ensure() async {
    for (final d in [recordingsDir, imagesDir, incomingDir, exportDir]) {
      if (!await d.exists()) await d.create(recursive: true);
    }
  }

  String absolute(String relative) =>
      p.isAbsolute(relative) ? relative : p.join(root.path, relative);

  String relative(String absolutePath) {
    if (!p.isAbsolute(absolutePath)) return absolutePath;
    return p.relative(absolutePath, from: root.path);
  }

  /// 新的录音文件相对路径。
  String newRecordingPath() {
    final now = DateTime.now();
    final stamp =
        '${now.year}${_two(now.month)}${_two(now.day)}_'
        '${_two(now.hour)}${_two(now.minute)}${_two(now.second)}';
    return p.join('recordings', 'dream_$stamp.m4a');
  }

  String newImagePath() {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    return p.join('cards', 'card_$stamp.png');
  }

  /// 扫描临时目录恢复有效片段（录制进程被终止时）。
  /// 返回可用的相对路径列表（空文件视为无效）。
  Future<List<String>> scanRecoverable() async {
    if (!await incomingDir.exists()) return const [];
    final out = <String>[];
    for (final f in incomingDir.listSync()) {
      if (f is! File) continue;
      try {
        if (await f.length() > 2048) out.add(relative(f.path));
      } catch (_) {}
    }
    return out;
  }

  /// 把临时文件移入应用私有目录（先完整落盘再关联草稿）。
  Future<String> adoptIncoming(String absoluteTemp) async {
    await ensure();
    final name = p.basename(absoluteTemp);
    final target = File(p.join(root.path, 'recordings', 'recovered_$name'));
    final src = File(absoluteTemp);
    await src.rename(target.path);
    return relative(target.path);
  }

  /// 恢复扫描结束后清空临时目录（仅在完全没有文件时删除）。
  void clearRecovered() {
    try {
      if (incomingDir.existsSync() && incomingDir.listSync().isEmpty) {
        incomingDir.deleteSync();
      }
    } catch (_) {}
  }

  Future<bool> deleteFile(String relativeOrAbsolute) async {
    final f = File(absolute(relativeOrAbsolute));
    if (await f.exists()) {
      await f.delete();
      return true;
    }
    return false;
  }

  static String _two(int v) => v.toString().padLeft(2, '0');
}
