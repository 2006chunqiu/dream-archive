import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../data/kb_database.dart';
import '../data/kb_importer.dart';

class KbUpdateService {
  KbUpdateService(this.kb, {http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? http.Client.new;

  final KbDatabase kb;
  final http.Client Function() _clientFactory;
  static const _maxSnapshotBytes = 8 * 1024 * 1024;
  static const _timeout = Duration(seconds: 25);

  /// Returns null when the published version is already installed.
  Future<KbImportResult?> update(
    Uri manifestUrl, {
    required int appBuild,
  }) async {
    if (manifestUrl.scheme != 'https' ||
        manifestUrl.host.isEmpty ||
        manifestUrl.userInfo.isNotEmpty ||
        manifestUrl.hasFragment) {
      throw const FormatException('知识库清单需要有效的 HTTPS 地址');
    }
    final client = _clientFactory();
    try {
      final raw = await _get(client, manifestUrl, 16 * 1024);
      final manifest = jsonDecode(utf8.decode(raw));
      if (manifest is! Map<String, dynamic>) {
        throw const FormatException('知识库发布清单无效');
      }
      final schema = manifest['schema_version'];
      final version = manifest['kb_version'];
      final number = manifest['release_number'];
      final minBuild = manifest['minimum_app_build'];
      final size = manifest['size'];
      final hash = manifest['sha256'];
      final snapshot = manifest['snapshot'];
      if (schema is! int || schema != KbImporter.supportedSchema) {
        throw const FormatException('该知识包需要更新版本的 App');
      }
      if (version is! String ||
          number is! int ||
          number < 1 ||
          minBuild is! int ||
          minBuild < 1 ||
          size is! int ||
          size < 1 ||
          size > _maxSnapshotBytes ||
          hash is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash) ||
          snapshot is! String ||
          !RegExp(r'^kb-[A-Za-z0-9._-]+\.json$').hasMatch(snapshot)) {
        throw const FormatException('知识库发布清单字段不完整或无效');
      }
      if (minBuild > appBuild) {
        throw const FormatException('请更新 App 后再下载该知识包');
      }
      if (number <= await kb.installedReleaseNumber()) return null;
      final bytes = await _get(client, manifestUrl.resolve(snapshot), size);
      if (bytes.length != size || sha256.convert(bytes).toString() != hash) {
        throw const FormatException('知识包大小或 SHA-256 校验失败');
      }
      return await KbImporter(kb).importFromJson(
        utf8.decode(bytes),
        expectedVersion: version,
        releaseNumber: number,
        sha256: hash,
      );
    } finally {
      client.close();
    }
  }

  Future<Uint8List> _get(http.Client client, Uri uri, int maxBytes) async {
    Future<Uint8List> read() async {
      final response = await client.send(
        http.Request('GET', uri)..followRedirects = false,
      );
      if (response.statusCode != 200) {
        throw FormatException('知识库服务器返回 HTTP ${response.statusCode}');
      }
      if ((response.contentLength ?? 0) > maxBytes) {
        throw const FormatException('知识包超过大小限制');
      }
      final data = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        if (data.length + chunk.length > maxBytes) {
          throw const FormatException('知识包超过大小限制');
        }
        data.add(chunk);
      }
      return data.takeBytes();
    }

    return read().timeout(_timeout);
  }
}
