import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 凭据安全存储适配层（§八 密钥与文件 / §十 数据清单）
///
/// 仅凭据经安卓 Keystore 保护的存储读取；签名密钥与 API 密钥不进仓库与 APK 资源。
/// 平台不支持时（如单元测试）退回内存实现，保证应用可用，但不落盘。
class CredentialStore {
  CredentialStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
          );

  CredentialStore.temporary() : _storage = const FlutterSecureStorage() {
    _secureAvailable = false;
  }

  final FlutterSecureStorage _storage;
  final Map<String, String> _memory = {};
  bool _secureAvailable = true;

  // Independent of all self-supplied keys. One random identifier per installation.
  Future<String>? _pending;
  Future<String> experienceKey() =>
      _pending ??= _installation().whenComplete(() => _pending = null);

  Future<String> _installation() async {
    const name = 'dream_experience_install_1';
    final saved = await read(name);
    if (saved != null && RegExp(r'^da1_[0-9a-f]{64}$').hasMatch(saved))
      return saved;
    final rng = Random.secure();
    final id =
        'da1_' +
        List.generate(
          32,
          (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
    await write(name, id);
    return id;
  }

  static const String apiKeyKey = 'ai_api_key';
  static const String asrKeyKey = 'asr_api_key';
  static const String imageKeyKey = 'image_api_key';

  Future<void> write(String key, String value) async {
    if (_secureAvailable) {
      try {
        await _storage.write(key: key, value: value);
        return;
      } on PlatformException {
        _secureAvailable = false;
      } on MissingPluginException {
        _secureAvailable = false;
      }
    }
    _memory[key] = value;
  }

  Future<String?> read(String key) async {
    if (_secureAvailable) {
      try {
        return await _storage.read(key: key);
      } on PlatformException {
        _secureAvailable = false;
      } on MissingPluginException {
        _secureAvailable = false;
      }
    }
    return _memory[key];
  }

  Future<void> delete(String key) async {
    if (_secureAvailable) {
      try {
        await _storage.delete(key: key);
        return;
      } on PlatformException {
        _secureAvailable = false;
      } on MissingPluginException {
        _secureAvailable = false;
      }
    }
    _memory.remove(key);
  }

  Future<void> deleteAll() async {
    if (_secureAvailable) {
      try {
        await _storage.deleteAll();
      } on PlatformException {
        _secureAvailable = false;
      } on MissingPluginException {
        _secureAvailable = false;
      }
    }
    _memory.clear();
  }

  /// 凭据脱敏展示：只保留后 4 位。
  static String mask(String? key) {
    if (key == null || key.isEmpty) return '未填写';
    if (key.length <= 4) return '••••';
    return '••••••••${key.substring(key.length - 4)}';
  }
}
