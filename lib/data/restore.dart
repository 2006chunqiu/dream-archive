import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/time.dart';
import '../platform/storage.dart';
import 'db.dart';
import 'dream_repository.dart';

typedef RowData = Map<String, dynamic>;

class LocalCopy {
  LocalCopy._(this.dreams, this.other, this.creations, this.clips);
  final List<RowData> dreams, creations;
  final Map<String, List<RowData>> other;
  final Map<String, Uint8List> clips;
  static LocalCopy parse(Map<String, Uint8List> files) {
    if (files.length > 1024) throw const FormatException();
    if (files.values.fold<int>(0, (n, e) => n + e.length) > 24 * 1024 * 1024)
      throw const FormatException();
    dynamic decode(String key) => jsonDecode(utf8.decode(files['$key.json']!));
    List<RowData> rows(dynamic x) {
      if (x is! List || x.length > 40000) throw const FormatException();
      final list = List<RowData>.from(x);
      if (list.any(
        (r) => r.values.any(
          (v) => v != null && v is! String && v is! bool && v is! int,
        ),
      ))
        throw const FormatException();
      return list;
    }

    final m = decode('manifest') as RowData;
    if (m['app'] != 'dream_archive' ||
        m['mode'] != 'personal' ||
        m['schema_version'] != 4)
      throw const FormatException();
    final dreams = rows(decode('dreams')),
        creations = rows(decode('creations'));
    final related = decode('context') as RowData;
    final other = {
      for (final k in ['symbols', 'people', 'followups', 'pre_sleep', 'series'])
        k: rows(related[k]),
    };
    final clips = <String, Uint8List>{};
    final ids = <int>{};
    bool day(String s) =>
        RegExp(r'^\d{4}-\d\d-\d\d$').hasMatch(s) &&
        DreamTime.dateKey(DateTime.parse(s)) == s;
    if (m['dreams'] != dreams.length) throw const FormatException();
    for (final d in dreams) {
      final id = d['id'] as int;
      if (id <= 0 ||
          !ids.add(id) ||
          !day(d['night_date']) ||
          DateTime.tryParse(d['recorded_at']) == null)
        throw const FormatException();
      if (!const {
        'ready',
        'local_draft',
        'recording',
        'pending_asr',
        'pending_ai',
        'review',
      }.contains(d['status']))
        throw const FormatException();
      for (final key in [
        'transcript_clean',
        'transcript_raw',
        'title',
        'summary',
        'mood',
      ]) {
        if (d[key] != null && d[key] is! String) throw const FormatException();
      }
      if (d['audio_duration_ms'] != null &&
          (d['audio_duration_ms'] is! int || d['audio_duration_ms'] < 0))
        throw const FormatException();
      final file = d['audio'];
      if (file != null) {
        if (file != 'recordings/dream_$id.m4a' || m['includes_audio'] != true)
          throw const FormatException();
        final clip = files[file]!;
        if (clip.length < 16 || ascii.decode(clip.sublist(4, 8)) != 'ftyp')
          throw const FormatException();
        clips[file] = clip;
      }
    }
    for (final s in other['pre_sleep']!) {
      if (!day(s['log_date'])) throw const FormatException();
    }
    if (files.length != clips.length + 4) throw const FormatException();
    return LocalCopy._(dreams, other, creations, clips);
  }

  Future<void> apply(DreamDb db, AppStorage storage) async {
    final written = <File>[];
    try {
      await db.transaction(() async {
        for (final name in [
          'dreams WHERE is_sample=0',
          'creations',
          'pre_sleep_logs',
          'dream_series',
        ]) {
          if ((await db.query('SELECT 1 FROM $name LIMIT 1')).isNotEmpty)
            throw StateError('nonempty');
        }
        final now = DreamTime.nowIso();
        final ids = <int, int>{}, series = <int, int>{}, people = <int, int>{};
        Future<int> insert(String table, RowData values) async {
          final sql =
              'INSERT INTO $table (${values.keys.join(",")}) VALUES (${values.keys.map((_) => "?").join(",")}) RETURNING id';
          return (await db.query(sql, values.values.toList())).single['id']
              as int;
        }

        for (final s in other['series']!) {
          series[s['id']] = await insert('dream_series', {
            'title': s['title'],
            'theme': s['theme'],
            'created_at': now,
          });
        }
        for (final d in dreams) {
          String? relative;
          if (d['audio'] != null) {
            final f = File(
              '${storage.recordingsDir.path}/restore_${DateTime.now().microsecondsSinceEpoch}_${d['id']}.m4a',
            );
            await f.create(exclusive: true);
            written.add(f);
            await f.writeAsBytes(clips[d['audio']]!, flush: true);
            relative = storage.relative(f.path);
          }
          ids[d['id']] = await insert('dreams', {
            for (final key in [
              'night_date',
              'recorded_at',
              'title',
              'summary',
              'mood',
              'mood_intensity',
              'transcript_clean',
              'transcript_raw',
            ])
              key: d[key],
            for (final key in ['is_lucid', 'is_nightmare', 'is_interrupted'])
              key: d[key] == true ? 1 : 0,
            'audio_path': relative,
            'audio_duration_ms': relative == null
                ? 0
                : d['audio_duration_ms'] ?? 0,
            'wake_mode': relative == null ? 'text' : 'voice',
            'series_id': d['series_id'] == null
                ? null
                : series[d['series_id']]!,
            'status': d['status'] == 'ready' ? 'ready' : 'review',
            'created_at': now,
            'updated_at': now,
          });
        }
        if (db.ftsTrigramAvailable) {
          await db.run("""INSERT OR REPLACE INTO dreams_fts(rowid,title,body)
            SELECT id,coalesce(title,''),coalesce(transcript_clean,transcript_raw,'')
            FROM dreams WHERE status='ready' AND is_sample=0""");
        }
        for (final r in other['symbols']!) {
          final name = r['name'] as String;
          final norm = DreamRepository.normalizeSymbol(name), kind = r['kind'];
          await db.run(
            'INSERT OR IGNORE INTO symbols(name,normalized_name,kind,created_at) VALUES(?,?,?,?)',
            [name, norm, kind, now],
          );
          if (r['is_dream_sign'] == 1)
            await db.run(
              'UPDATE symbols SET is_dream_sign=1 WHERE normalized_name=? AND kind=?',
              [norm, kind],
            );
          final sid = (await db.query(
            'SELECT id FROM symbols WHERE normalized_name=? AND kind=?',
            [norm, kind],
          )).single['id'];
          await db.run(
            'INSERT INTO dream_symbols(dream_id,symbol_id,evidence_quote,salience) VALUES(?,?,?,?)',
            [ids[r['dream_id']]!, sid, r['evidence_quote'], r['salience']],
          );
        }
        for (final r in other['people']!) {
          final pid = people[r['person_id']] ??= await insert('people', {
            'alias': r['alias'],
            'display_name': r['display_name'],
            'relation': r['relation'],
            'created_at': now,
          });
          await db.run(
            'INSERT INTO dream_people(dream_id,person_id,role,persona) VALUES(?,?,?,?)',
            [ids[r['dream_id']]!, pid, r['role'], r['persona']],
          );
        }
        for (final r in other['followups']!) {
          await insert('followups', {
            'dream_id': ids[r['dream_id']]!,
            for (final k in ['question', 'answer', 'skipped', 'asked_at'])
              k: r[k],
          });
        }
        for (final r in other['pre_sleep']!) {
          await insert('pre_sleep_logs', {
            for (final k in [
              'log_date',
              'day_residue',
              'caffeine',
              'exercise',
              'stress',
              'incubation_goal',
              'morning_sleep_quality',
              'created_at',
              'highlight',
              'highlight_emotion',
              'highlight_intensity',
              'highlight_detail',
              'is_backfilled',
            ])
              k: r[k],
          });
        }
        for (final r in creations) {
          await insert('creations', {
            'dream_id': r['dream_id'] == null ? null : ids[r['dream_id']]!,
            'type': r['type'],
            'content_text': r['content_text'],
            'is_ai_generated': r['is_ai_generated'] == true ? 1 : 0,
            'params_json': jsonEncode({'title': r['title']}),
            'created_at': r['created_at'],
          });
        }
      });
    } catch (_) {
      for (final file in written) {
        try {
          await file.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }
}
