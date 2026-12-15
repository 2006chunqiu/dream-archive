import 'dart:convert';
import 'dart:io';

import 'kb_database.dart';

/// 知识库快照导入结果。
class KbImportResult {
  KbImportResult({
    required this.ok,
    required this.version,
    this.concepts = 0,
    this.cards = 0,
    this.sources = 0,
    this.error,
  });

  final bool ok;
  final String version;
  final int concepts;
  final int cards;
  final int sources;
  final String? error;
}

/// 把知识库快照 JSON 导入本地知识库。
///
/// 依据方案 §十二「版本分发」：
/// - 在事务内校验并替换公开资料，保留本地反馈
/// - 校验失败或版本不兼容时保留旧库
/// - 发布清单带 SHA-256
class KbImporter {
  KbImporter(this.kb);

  final KbDatabase kb;

  /// 当前支持的数据包结构版本。
  static const int supportedSchema = 1;

  /// 从文件导入。
  Future<KbImportResult> importFromFile(String path) async {
    try {
      final raw = await File(path).readAsString();
      return await importFromJson(raw);
    } catch (e) {
      return KbImportResult(ok: false, version: '', error: '读取失败：$e');
    }
  }

  /// 从 JSON 字符串导入（可先校验再替换）。
  Future<KbImportResult> importFromJson(
    String raw, {
    String? expectedVersion,
    int? releaseNumber,
    String? sha256,
  }) async {
    Map<String, dynamic> data;
    try {
      data = jsonDecode(raw) as Map<String, dynamic>;
    } catch (e) {
      return KbImportResult(ok: false, version: '', error: 'JSON 格式错误');
    }

    final schema = data['schema_version'];
    final version = data['kb_version'];
    if (schema is! int ||
        schema != supportedSchema ||
        version is! String ||
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$').hasMatch(version)) {
      return KbImportResult(ok: false, version: '', error: '知识包格式或数据版本不兼容');
    }
    if (expectedVersion != null && version != expectedVersion) {
      return KbImportResult(ok: false, version: version, error: '数据版本与发布清单不一致');
    }

    try {
      await kb.transaction((tx) async {
        for (final key in _tables) {
          final rows = data[key];
          if (rows is! List || rows.any((r) => r is! Map<String, dynamic>)) {
            throw FormatException('缺少数据表或记录格式错误：$key');
          }
        }
        if (_list(data['cards']).isEmpty || _list(data['concepts']).isEmpty) {
          throw const FormatException('空知识包');
        }
        if (_list(data['cards']).any((c) => c['kind'] == 'personal') ||
            _list(data['sources']).any((s) => s['kind'] == 'personal')) {
          throw const FormatException('公共知识包包含个人资料');
        }
        if (_list(data['cards']).any((c) => c['status'] != 'published')) {
          throw const FormatException('公共知识包包含未发布的资料卡');
        }
        final active = await tx.installedReleaseNumber();
        if (active > 0 && (releaseNumber == null || releaseNumber <= active)) {
          throw const FormatException('本地已安装同版或更新的知识包');
        }
        await tx.wipe();

        for (final c in _list(data['concepts'])) {
          await tx.run(
            'INSERT INTO kb_concepts(id, kind, name, name_trad, lang, disambig, created_at) '
            'VALUES (?,?,?,?,?,?,?)',
            [
              c['id'],
              c['kind'],
              c['name'],
              c['name_trad'],
              c['lang'] ?? 'zh',
              c['disambig'],
              _now(),
            ],
          );
        }

        for (final a in _list(data['aliases'])) {
          await tx.run(
            'INSERT OR IGNORE INTO kb_aliases(concept_id, alias, alias_norm, lang) '
            'VALUES (?,?,?,?)',
            [
              a['concept_id'],
              a['alias'],
              KbDatabase.normalize(a['alias'] as String),
              a['lang'] ?? 'zh',
            ],
          );
        }

        for (final s in _list(data['sources'])) {
          await tx.run(
            'INSERT INTO kb_sources(id, kind, title, institution, created_at) VALUES (?,?,?,?,?)',
            [s['id'], s['kind'], s['title'], s['institution'], _now()],
          );
        }

        for (final v in _list(data['source_versions'])) {
          await tx.run(
            'INSERT INTO kb_source_versions(id, source_id, edition, authors, translator, '
            'language, issued, identifier, identifier_type, url, license, license_url, '
            'verified_at, notes) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
            [
              v['id'],
              v['source_id'],
              v['edition'],
              v['authors'],
              v['translator'],
              v['language'] ?? 'zh',
              v['issued'],
              v['identifier'],
              v['identifier_type'],
              v['url'],
              v['license'],
              v['license_url'],
              v['verified_at'],
              v['notes'],
            ],
          );
          // 访问状态（补订版附录：与取证、许可分开保存）
          final access = v['access'] as Map<String, dynamic>?;
          if (access != null) {
            await tx.run(
              'INSERT INTO kb_access_log(id, source_version_id, entry_url, resource_kind, '
              'http_status, outcome, checked_at, note) VALUES (?,?,?,?,?,?,?,?)',
              [
                'acc_${v['id']}',
                v['id'],
                v['url'] ?? '',
                'page',
                access['status'],
                access['outcome'] ?? 'unknown',
                v['verified_at'] ?? _now(),
                access['note'],
              ],
            );
          }
        }

        for (final p in _list(data['passages'])) {
          await tx.run(
            'INSERT INTO kb_passages(id, source_version_id, locator, public_level, quote, '
            'summary, fingerprint, evidence_state) VALUES (?,?,?,?,?,?,?,?)',
            [
              p['id'],
              p['source_version_id'],
              p['locator'],
              p['public_level'] ?? 'summary',
              p['public_level'] == 'full' || p['public_level'] == 'excerpt'
                  ? p['quote']
                  : null,
              p['summary'],
              p['fingerprint'],
              p['evidence_state'] ?? 'category',
            ],
          );
        }

        for (final c in _list(data['cards'])) {
          await tx.run(
            'INSERT INTO kb_cards(id, concept_id, kind, created_at, current_revision, status) '
            'VALUES (?,?,?,?,?,?)',
            [
              c['id'],
              c['concept_id'],
              c['kind'],
              _now(),
              (c['current_revision'] as num?)?.toInt() ?? 1,
              c['status'] ?? 'published',
            ],
          );
        }

        for (final r in _list(data['card_revisions'])) {
          await tx.run(
            'INSERT INTO kb_card_revisions(card_id, revision, title, statement, applies, '
            'limits, scope, view_type, region, era, lang, reviewed_at, review_note) '
            'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
            [
              r['card_id'],
              r['revision'] ?? 1,
              r['title'],
              r['statement'],
              r['applies'],
              r['limits'],
              r['scope'],
              r['view_type'] ?? 'background',
              r['region'],
              r['era'],
              r['lang'] ?? 'zh',
              r['reviewed_at'],
              r['review_note'],
            ],
          );
        }

        for (final e in _list(data['card_evidence'])) {
          await tx.run(
            'INSERT INTO kb_card_evidence(card_id, revision, passage_id, evidence_role, '
            'editor_note) VALUES (?,?,?,?,?)',
            [
              e['card_id'],
              e['revision'] ?? 1,
              e['passage_id'],
              e['evidence_role'] ?? 'support',
              e['editor_note'],
            ],
          );
        }

        for (final g in _list(data['edges'])) {
          await tx.run(
            'INSERT INTO kb_edges(id, from_id, to_id, relation, card_id, revision, rationale) '
            'VALUES (?,?,?,?,?,?,?)',
            [
              g['id'],
              g['from_id'],
              g['to_id'],
              g['relation'],
              g['card_id'],
              g['revision'],
              g['rationale'],
            ],
          );
        }

        final invalid = await tx.query("""
SELECT 1 FROM kb_cards c
WHERE NOT EXISTS (SELECT 1 FROM kb_card_revisions r
  WHERE r.card_id=c.id AND r.revision=c.current_revision)
OR (c.status='published' AND NOT EXISTS (SELECT 1 FROM kb_card_evidence e
  WHERE e.card_id=c.id AND e.revision=c.current_revision))
UNION ALL
SELECT 1 FROM kb_card_evidence e WHERE NOT EXISTS (
  SELECT 1 FROM kb_card_revisions r WHERE r.card_id=e.card_id AND r.revision=e.revision)
UNION ALL
SELECT 1 FROM kb_edges e
WHERE NOT EXISTS (SELECT 1 FROM kb_concepts c WHERE c.id=e.from_id)
   OR NOT EXISTS (SELECT 1 FROM kb_concepts c WHERE c.id=e.to_id)
   OR (e.card_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM kb_card_revisions r
       WHERE r.card_id=e.card_id AND r.revision=e.revision))
   OR (e.card_id IS NULL AND e.revision IS NOT NULL)
LIMIT 1
""");
        if (invalid.isNotEmpty) {
          throw const FormatException('缺少当前修订、证据或图谱目标');
        }
        if (releaseNumber != null) {
          await tx.run(
            "INSERT OR REPLACE INTO kb_meta(key,value) VALUES ('kb_release_number',?)",
            [releaseNumber.toString()],
          );
        }
        await tx.run(
          "UPDATE kb_releases SET status='superseded' WHERE status='active'",
        );
        await tx.run(
          "INSERT OR REPLACE INTO kb_meta(key, value) VALUES ('kb_version', ?)",
          [version],
        );
        await tx.run(
          "INSERT OR REPLACE INTO kb_releases(version, schema_version, published_at, "
          "card_count, sha256, notes, status) VALUES (?,?,?,?,?,?, 'active')",
          [version, schema, _now(), _list(data['cards']).length, sha256, null],
        );
      });
    } catch (e) {
      return KbImportResult(
        ok: false,
        version: version,
        error: e is FormatException ? e.message : '数据内容无效，已保留原知识库',
      );
    }

    kb.releaseVersion = version;
    return KbImportResult(
      ok: true,
      version: version,
      concepts: _list(data['concepts']).length,
      cards: _list(data['cards']).length,
      sources: _list(data['sources']).length,
    );
  }

  static const _tables = [
    'concepts',
    'aliases',
    'sources',
    'source_versions',
    'passages',
    'cards',
    'card_revisions',
    'card_evidence',
    'edges',
  ];

  static List<Map<String, dynamic>> _list(Object? v) {
    if (v is List) return v.whereType<Map<String, dynamic>>().toList();
    return const [];
  }

  static String _now() => DateTime.now().toUtc().toIso8601String();
}
