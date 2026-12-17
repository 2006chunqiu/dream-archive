import '../ai/client.dart';
import '../core/time.dart';
import 'db.dart';

/// 设置、授权（同意）与调用日志（M7 / §十 用户授权与撤销）。
///
/// 凭据不写入数据库：只经安全存储适配层读取（见 [CredentialStore]）。
class SettingsRepository {
  // A grant belongs to the saved route. Reject stale clients even after
  // permission is re-enabled for another host.
  Future<bool> allows(String scope, ServiceConfig cfg) async {
    final all = await allSettings();
    bool yes(String key) => const {'true', '1'}.contains(all['consent_$key']);
    return yes(scope) &&
        (scope != 'embedding' || yes('text')) &&
        cfg.provider != 'none' &&
        cfg.provider == all['service_provider'] &&
        cfg.baseUrl == (all['service_base_url'] ?? '') &&
        cfg.effectiveAsrBaseUrl ==
            ((all['service_asr_base_url'] ?? '').trim().isEmpty
                ? cfg.baseUrl
                : all['service_asr_base_url']!.trim());
  }

  SettingsRepository(this.db);
  final DreamDb db;

  Future<Set<String>> bookmarkedCards() async {
    final rows = await db.query(
      "SELECT substr(key,9) AS card_id FROM app_settings WHERE substr(key,1,8)='kb.mark.' AND value='true'",
    );
    return rows.map((r) => r['card_id'] as String).toSet();
  }

  Future<void> markCard(String id, bool saved) async {
    if (saved) {
      await setBool('kb.mark.$id', true);
    } else {
      await db.run('DELETE FROM app_settings WHERE key=?', ['kb.mark.$id']);
    }
  }

  /// Select the built-in service only for untouched release defaults.
  /// Merely enabling the route does not authorize any network request.
  Future<void> installExperienceDefault({required bool hasOwnKeys}) async {
    const flag = 'experience_default_v1';
    if (await getBool(flag)) return;
    await db.transaction(() async {
      final saved = await allSettings();
      if (!hasOwnKeys &&
          saved['service_provider'] == 'mock' &&
          saved['service_base_url'] == 'http://10.0.2.2:8787/v1' &&
          (saved['service_asr_base_url'] ?? '').isEmpty &&
          saved['service_chat_model'] == 'deepseek-chat' &&
          saved['service_asr_model'] == 'whisper-1' &&
          saved['service_embedding_model'] == 'dream-embed-v1') {
        for (final key in (await consents()).entries) {
          if (key.value) await revoke(key.key);
        }
        for (final e in ServiceConfig.experience.toJson().entries) {
          await set('service_${e.key}', e.value as String?);
        }
      }
      await setBool(flag, true);
    });
  }

  static const consentVersion = 'v0.2-2026-12';

  Future<String?> get(String key) async {
    final rows = await db.query(
      'SELECT value FROM app_settings WHERE key = ?',
      [key],
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<bool> getBool(String key, {bool fallback = false}) async {
    final v = await get(key);
    if (v == null) return fallback;
    return v == 'true' || v == '1';
  }

  Future<void> set(String key, String? value) async {
    await db.run(
      'INSERT INTO app_settings(key, value) VALUES (?, ?) '
      'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
      [key, value],
    );
  }

  Future<void> setBool(String key, bool value) =>
      set(key, value ? 'true' : 'false');

  /// 分阶段授权状态：asr（音频）、text（文本）、image（配图）、background（后台续跑）。
  Future<Map<String, bool>> consents() async => {
    'asr': await getBool('consent_asr'),
    'text': await getBool('consent_text'),
    'embedding': await getBool('consent_embedding'),
    'image': await getBool('consent_image'),
    'background': await getBool('consent_background'),
  };

  Future<bool> consented(String scope) => getBool('consent_$scope');

  /// 授权绑定服务设置：切换服务后需重新授权。
  Future<void> grant(String scope) async {
    await setBool('consent_$scope', true);
    await _logConsent(scope, 'granted');
  }

  Future<void> revoke(String scope) async {
    await setBool('consent_$scope', false);
    if (scope == 'text') await setBool('consent_embedding', false);
    await _logConsent(scope, 'revoked');
  }

  Future<void> _logConsent(String scope, String action) async {
    final rows = await db.query(
      'SELECT value FROM app_settings WHERE key = ?',
      ['consent_log'],
    );
    final history = <String>[];
    final prev = rows.isEmpty ? null : rows.first['value'] as String?;
    if (prev != null && prev.isNotEmpty) history.add(prev);
    history.add(
      '${DreamTime.nowIso()}|$scope|$action|${await get('service_provider')}',
    );
    await set('consent_log', history.join('\n'));
  }

  Future<List<String>> consentHistory() async {
    final v = await get('consent_log');
    if (v == null || v.isEmpty) return const [];
    return v.split('\n').reversed.toList();
  }

  Future<void> recordAiCall({
    required String feature,
    required String? provider,
    required String? model,
    required int durationMs,
    required String status,
    String? errorCode,
  }) async {
    await db.run(
      'INSERT INTO ai_call_logs(feature, provider, model, started_at, duration_ms, status, error_code) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        feature,
        provider,
        model,
        DreamTime.nowIso(),
        durationMs,
        status,
        errorCode,
      ],
    );
  }

  Future<List<Map<String, Object?>>> recentCalls({int limit = 20}) =>
      db.query('SELECT * FROM ai_call_logs ORDER BY id DESC LIMIT ?', [limit]);

  Future<Map<String, String>> allSettings() async {
    final rows = await db.query('SELECT key, value FROM app_settings');
    return {
      for (final r in rows) r['key'] as String: (r['value'] as String?) ?? '',
    };
  }

  /// 一键清除示例（F7.3）。示例库独立于个人库，清除不影响真实记录。
  Future<int> clearSamples() async {
    final rows = await db.query('SELECT id FROM dreams WHERE is_sample = 1');
    for (final r in rows) {
      final id = (r['id'] as num).toInt();
      await db.run('DELETE FROM interpretations WHERE dream_id = ?', [id]);
      await db.run('DELETE FROM followups WHERE dream_id = ?', [id]);
      await db.run('DELETE FROM dream_symbols WHERE dream_id = ?', [id]);
      await db.run('DELETE FROM dream_people WHERE dream_id = ?', [id]);
      await db.run('DELETE FROM dreams WHERE id = ?', [id]);
    }
    await db.run(
      'DELETE FROM symbols WHERE id NOT IN '
      '(SELECT DISTINCT symbol_id FROM dream_symbols)',
    );
    await db.run(
      'DELETE FROM people WHERE id NOT IN '
      '(SELECT DISTINCT person_id FROM dream_people)',
    );
    await setBool('samples_loaded', false);
    return rows.length;
  }

  /// 删除全部个人数据（S33）。示例保留由调用方决定。
  Future<void> clearAllPersonal() async {
    await db.transaction(() async {
      // 与数据删除一起提交清单，应用意外退出也能在下一次启动清理文件。
      await db.run("""
        INSERT OR IGNORE INTO app_settings(key,value)
        SELECT 'pending_cleanup_' || file, file FROM (
          SELECT audio_path AS file FROM dreams WHERE is_sample=0
          UNION SELECT image_path FROM creations WHERE dream_id IS NULL OR dream_id IN (SELECT id FROM dreams WHERE is_sample=0)
        ) WHERE file IS NOT NULL AND file<>'' """);
      if (db.ftsTrigramAvailable) {
        await db.run(
          'DELETE FROM dreams_fts WHERE rowid IN (SELECT id FROM dreams WHERE is_sample=0)',
        );
      }
      await db.run(
        'DELETE FROM creations WHERE dream_id IS NULL OR dream_id IN (SELECT id FROM dreams WHERE is_sample=0)',
      );
      await db.run('DELETE FROM interpretations WHERE dream_id IS NULL');
      await db.run('DELETE FROM dream_series');
      await db.run("DELETE FROM app_settings WHERE substr(key,1,8)='kb.mark.'");
      await db.run('DELETE FROM dreams WHERE is_sample = 0');
      await db.run('DELETE FROM pre_sleep_logs');
      await db.run('DELETE FROM reminders');
      await db.run('DELETE FROM experiments');
      await db.run('DELETE FROM agent_runs');
      await db.run('DELETE FROM ai_call_logs');
      await db.run(
        "DELETE FROM app_settings WHERE key='local_feedback' OR key LIKE 'portrait.note.%'",
      );
      await db.run(
        'DELETE FROM symbols WHERE id NOT IN '
        '(SELECT DISTINCT symbol_id FROM dream_symbols)',
      );
      await db.run(
        'DELETE FROM people WHERE id NOT IN '
        '(SELECT DISTINCT person_id FROM dream_people)',
      );
    });
  }

  /// 数据概况（S33 展示）
  Future<Map<String, int>> dataSummary() async {
    Future<int> count(String table, {String? where}) async {
      final rows = await db.query(
        'SELECT count(*) AS n FROM $table${where == null ? '' : ' WHERE $where'}',
      );
      return (rows.first['n'] as num).toInt();
    }

    return {
      'dreams': await count(
        'dreams',
        where: "is_sample = 0 AND status = 'ready'",
      ),
      'samples': await count('dreams', where: 'is_sample = 1'),
      'drafts': await count(
        'dreams',
        where: "is_sample = 0 AND status <> 'ready'",
      ),
      'recordings': await count(
        'dreams',
        where: "is_sample = 0 AND audio_path IS NOT NULL",
      ),
      'symbols': await count('symbols'),
      'people': await count('people'),
      'preSleep': await count('pre_sleep_logs'),
      'interpretations': await count('interpretations'),
      'creations': await count('creations'),
    };
  }
}
