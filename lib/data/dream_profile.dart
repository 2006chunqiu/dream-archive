import '../core/models.dart';
import '../core/time.dart';
import 'db.dart';
import 'motif_words.dart';

/// 每场梦只有一个样本，不让多个人物和意象的关联行放大分母。
class ProfileDream {
  ProfileDream(Map<String, Object?> r)
    : id = r['id'] as int,
      revision = r['revision'] as int? ?? 1,
      night = r['night_date'] as String,
      title = (r['title'] as String?)?.trim() ?? '',
      text = (r['body'] as String?)?.trim() ?? '',
      mood = Mood.fromCode(r['mood'] as String?),
      intensity = r['mood_intensity'] as int?,
      stress = r['stress'] as int?,
      caffeine = r['caffeine'] as String?,
      exercise = r['exercise'] as String?,
      dayMood = r['highlight_emotion'] as String?,
      highlight = (r['day'] as String?)?.trim() ?? '',
      interrupted = r['is_interrupted'] == 1,
      lucid = r['is_lucid'] == 1,
      nightmare = r['is_nightmare'] == 1;
  final int id, revision;
  final String night, title, text, highlight;
  final Mood? mood;
  final int? intensity, stress;
  final String? caffeine, exercise, dayMood;
  final bool interrupted, lucid, nightmare;
  final symbols = <String, String>{};
  final people = <String>{};
  bool literal = false;
  String get name => title.isEmpty ? '未命名的梦' : title;
  String get snippet => text.length <= 100
      ? text
      : '${String.fromCharCodes(text.runes.take(96))}…';
}

typedef ProfileGroup = ({String name, List<ProfileDream> dreams});

class ProfilePeriod {
  ProfilePeriod(this.dreams);
  final List<ProfileDream> dreams;
  int get count => dreams.length;
  late final nights = dreams.map((d) => d.night).toSet().length;
  bool get enough => count >= 5 && nights >= 3;
  static List<ProfileGroup> groups(
    Iterable<ProfileDream> items,
    Iterable<String> Function(ProfileDream) by,
  ) {
    final buckets = <String, List<ProfileDream>>{};
    for (final d in items) {
      for (final key in by(d).toSet()) {
        if (key.trim().isNotEmpty) (buckets[key] ??= []).add(d);
      }
    }
    final out = [
      for (final e in buckets.entries) (name: e.key, dreams: e.value),
    ];
    out.sort((a, b) {
      final diff = b.dreams.length.compareTo(a.dreams.length);
      if (diff != 0) return diff;
      final date = b.dreams.first.night.compareTo(a.dreams.first.night);
      return date != 0 ? date : a.name.compareTo(b.name);
    });
    return out;
  }

  late final themes = groups(dreams, (d) => d.symbols.keys);
  late final cast = groups(dreams, (d) => d.people);
  late final moods = groups(dreams, (d) => [if (d.mood != null) d.mood!.label]);
  late final tagged = themes.isEmpty
      ? 0
      : dreams.where((d) => d.symbols.isNotEmpty).length;
  late final feelingCount = dreams.where((d) => d.mood != null).length;
  late final recurring = themes
      .where((e) => e.dreams.map((v) => v.night).toSet().length >= 2)
      .toList();
  late final duets = groups(dreams, (d) sync* {
    final tags = d.symbols.keys.take(12).toList()..sort();
    for (int i = 0; i < tags.length; i++) {
      for (int j = i + 1; j < tags.length; j++) {
        yield '${tags[i]} · ${tags[j]}';
      }
    }
  }).where((e) => e.dreams.map((v) => v.night).toSet().length >= 2).toList();
  late final flags = <ProfileGroup>[
    (name: '中断', dreams: dreams.where((d) => d.interrupted).toList()),
    (name: '清醒梦', dreams: dreams.where((d) => d.lucid).toList()),
    (name: '噩梦', dreams: dreams.where((d) => d.nightmare).toList()),
  ];
  late final top = recurring.firstOrNull;
  late final topFeeling = top == null
      ? <ProfileGroup>[]
      : groups(top!.dreams, (d) => [if (d.mood != null) d.mood!.label]);
  String get title {
    if (!enough) return '初见梦境';
    if (top == null) return moods.isEmpty ? '散落的片段' : '${moods.first.name}的片段';
    final key = top!.name;
    final next = recurring.skip(1).firstOrNull;
    if (next != null && next.name.length + key.length <= 7)
      return '${key}与${next.name}';
    return '「$key」的回声';
  }

  String get note {
    if (!enough) return '样本不足。累计至少 5 场、分布在 3 个不同夜晚后，再归纳反复出现的主题。';
    if (top == null) return '暂时没有跨夜重复的意象。可以在编辑梦时补上对你有意义的词。';
    final subject = top!;
    final n = subject.dreams.length;
    final days = subject.dreams.map((d) => d.night).toSet().length;
    final first = topFeeling.firstOrNull;
    final tied =
        first != null &&
        topFeeling.length > 1 &&
        topFeeling[1].dreams.length == first.dreams.length;
    final mood = first == null || first.dreams.length < 2
        ? ''
        : tied
        ? '其中有 ${first.dreams.length} 场标为「${first.name}」，也有同样多标为「${topFeeling[1].name}」。'
        : '其中 ${first.dreams.length} 场标为「${first.name}」。';
    return '你在 $days 个夜晚的 $n 场梦里遇见「${subject.name}」。$mood';
  }

  /// 同一个夜晚有多场梦时，只要有一场标为紧张就计为一夜。
  List<ProfileDream> pressure(bool high) => dreams
      .where(
        (d) =>
            d.stress != null &&
            d.mood != null &&
            (high
                ? d.stress! >= 4 && d.stress! <= 5
                : d.stress! >= 1 && d.stress! <= 2),
      )
      .toList();
  static int nightsOf(Iterable<ProfileDream> items) =>
      items.map((d) => d.night).toSet().length;
  static int tenseNights(Iterable<ProfileDream> items) =>
      nightsOf(items.where((d) => d.mood == Mood.tense));
}

class DreamProfile {
  DreamProfile(this.current, this.previous, this.start, this.end);
  final ProfilePeriod current;
  final ProfilePeriod? previous;
  final String? start;
  final String end;
  static Future<DreamProfile> load(
    DreamDb db, {
    int? days = 30,
    DateTime? now,
  }) async {
    if (days != null && days < 1) throw ArgumentError.value(days);
    final anchor = DreamTime.nightOf(now ?? DateTime.now());
    String ago(int n) =>
        DreamTime.dateKey(DateTime(anchor.year, anchor.month, anchor.day - n));
    final end = ago(0),
        start = days == null ? null : ago(days - 1),
        from = days == null ? '0000-01-01' : ago(days * 2 - 1);
    const valid =
        "d.is_sample=0 AND d.scope='personal' AND d.status='ready' AND d.night_date BETWEEN ? AND ?";
    final args = [from, end];
    final archive = await db.transaction(() async {
      final rows = await db.query(
        '''
     SELECT d.id,d.revision,d.title,d.night_date,coalesce(d.transcript_clean,d.transcript_raw) AS body,
       d.mood,d.mood_intensity,d.is_lucid,d.is_nightmare,d.is_interrupted,p.stress,p.caffeine,p.exercise,p.highlight_emotion,
       coalesce(nullif(p.highlight,''),p.day_residue) AS day
     FROM dreams d LEFT JOIN pre_sleep_logs p ON p.log_date=d.night_date
     WHERE $valid ORDER BY d.night_date DESC,d.recorded_at DESC,d.id DESC''',
        args,
      );
      final map = {for (final row in rows) row['id'] as int: ProfileDream(row)};
      for (final r in await db.query(
        '''SELECT d.id,s.name,ds.evidence_quote AS quote FROM dreams d
       JOIN dream_symbols ds ON ds.dream_id=d.id JOIN symbols s ON s.id=ds.symbol_id WHERE $valid
       ORDER BY s.name''',
        args,
      )) {
        final dream = map[r['id']]!;
        final quote = (r['quote'] as String?) ?? '';
        dream.symbols[(r['name'] as String).trim()] =
            quote.isNotEmpty && dream.text.contains(quote) ? quote : '';
      }
      for (final r in await db.query(
        '''SELECT d.id,p.alias FROM dreams d
       JOIN dream_people dp ON dp.dream_id=d.id JOIN people p ON p.id=dp.person_id WHERE $valid''',
        args,
      )) {
        map[r['id']]!.people.add(r['alias'] as String);
      }
      return map.values.toList();
    });
    for (final d in archive) {
      if (d.symbols.isEmpty && d.text.isNotEmpty) {
        for (final tag in MotifWords.tags(d.text)) {
          d.symbols[tag.name] = tag.quote ?? '';
          d.literal = true;
        }
      }
    }
    final period = ProfilePeriod(
      archive
          .where((d) => start == null || d.night.compareTo(start) >= 0)
          .toList(),
    );
    final prior = start == null
        ? null
        : ProfilePeriod(
            archive.where((d) => d.night.compareTo(start) < 0).toList(),
          );
    return DreamProfile(period, prior, start, end);
  }
}
