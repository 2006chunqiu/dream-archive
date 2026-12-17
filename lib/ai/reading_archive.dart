import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../core/models.dart';
import '../core/time.dart';
import '../data/db.dart';
import '../data/dream_profile.dart';
import '../data/kb_database.dart';
import '../data/misc_repository.dart';
import 'redaction.dart';
import 'safety.dart';

String excerpt(String text, int max) => text.runes.length <= max
    ? text
    : String.fromCharCodes(text.runes.take(max)) + '…';

class ReadingIssue implements Exception {
  const ReadingIssue(this.message, {this.care = false});
  final String message;
  final bool care;
  @override
  String toString() => message;
}

class ReadingSource {
  ReadingSource(
    this.key,
    this.label,
    this.body, {
    this.dream,
    this.log,
    this.card,
    this.reason = '',
    this.parent,
    this.dependencies = const [],
    this.stamp = '',
    this.members = const [],
  });
  final String key, label, body, reason, stamp;
  final String? parent;
  final ProfileDream? dream;
  final PreSleepLog? log;
  final KbCard? card;
  final List<String> dependencies;
  final List<ProfileDream> members;
  bool get public => card != null;
  bool get promptOnly => public && !card!.canSupportAiClaim;
  String get group => switch (key[0]) {
    'P' => '当前梦境',
    'H' => '旧梦',
    'A' => '个人画像',
    'D' => '睡前打点',
    'K' => '资料视角',
    _ => '提问线索',
  };
  // 标签和理由仅在本地显示。已脱敏的正文同时用于预览和请求。
  Map<String, Object?> get payload => {
    '类型': group,
    '片段': body,
    if (dream != null) '夜晚': dream!.night,
    if (log != null) '夜晚': log!.logDate,
    if (parent != null) '对应梦': parent,
    if (card != null) ...{
      '资料类型': card!.kindLabel,
      '用途': promptOnly ? '只能启发开放问题' : '仅限作品或研究背景',
      '范围': card!.scope,
      '限制': card!.limits,
    },
  };
}

class ReadingPlan {
  ReadingPlan(
    this.anchor,
    this.days,
    this.pinned,
    this.items,
    this.recommended,
    this.profileCount,
    this.nights,
    this.topics,
    this.kbVersion,
  );
  final ProfileDream anchor;
  final int days, profileCount, nights;
  final String? pinned, kbVersion;
  final Map<String, ReadingSource> items;
  final Set<String> recommended;
  final List<String> topics;

  Map<String, ReadingSource> pick(Set<String> chosen) {
    final result = <String, ReadingSource>{};
    for (final item in items.values) {
      if (item.key != 'P1' && !chosen.contains(item.key)) continue;
      if (item.parent != null && !result.containsKey(item.parent)) continue;
      result[item.key] = item;
    }
    return result;
  }

  String digest(Set<String> selected) {
    final inputs = pick(selected);
    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              anchor.id,
              days,
              if (inputs.values.any((s) => s.public)) kbVersion,
              for (final s in inputs.values)
                [
                  s.key,
                  s.payload,
                  s.stamp,
                  s.dependencies,
                  s.card?.id,
                  s.card?.revision,
                ],
            ]),
          ),
        )
        .toString();
  }

  int get missingDreams => (5 - profileCount).clamp(0, 5);
  int get missingNights => (3 - nights).clamp(0, 3);
  String get nextStep {
    final need = [
      if (missingDreams > 0) '$missingDreams 场梦',
      if (missingNights > 0) '$missingNights 个不同夜晚',
    ];
    if (need.isEmpty) return '可以对照已有画像，也可取消勾选。';
    return '所选时段还缺${need.join("、")}。只统计这场梦之前的夜晚。可以扩大时段，或先读这一场。';
  }

  String get summary =>
      items['A1']?.body ??
      '样本不足。此前有 $profileCount 场梦，分布在 $nights 夜。至少 5 场、跨 3 夜才归纳画像。';
}

class ReadingArchive {
  const ReadingArchive(this.db, this.kb);
  final DreamDb db;
  final KbDatabase kb;

  Future<List<({int id, String name, String night})>> list({
    String? pinned,
  }) async {
    final records = await db.query("""SELECT id,title,night_date,coalesce(transcript_clean,transcript_raw,'') AS body FROM dreams
  WHERE scope='personal' AND is_sample=0 AND status='ready' AND trim(coalesce(transcript_clean,transcript_raw,''))<>''
  ORDER BY night_date DESC,recorded_at DESC,id DESC""");
    if (pinned != null) {
      final c = await kb.card(pinned);
      if (c != null) {
        final names = (await kb.query(
          'SELECT alias FROM kb_aliases WHERE concept_id=?',
          [c.conceptId],
        )).map((e) => e['alias'] as String).toSet();
        bool match(Map<String, Object?> r) =>
            names.any((r['body'] as String).contains);
        final direct = records.where(match).toList();
        records.removeWhere(match);
        records.insertAll(0, direct);
      }
    }
    return [
      for (final r in records)
        (
          id: r['id'] as int,
          name: (r['title'] as String? ?? '').trim().isEmpty
              ? excerpt(r['body'] as String, 24)
              : r['title'] as String,
          night: r['night_date'] as String,
        ),
    ];
  }

  Future<ReadingPlan> load(int id, {int days = 90, String? pinned}) async {
    if (!const [30, 90, 0].contains(days)) throw const ReadingIssue('时间范围有误');

    final snapshot = await db.transaction(() async {
      final row = (await db.query(
        "SELECT night_date FROM dreams WHERE id=? AND status='ready' AND scope='personal' AND is_sample=0",
        [id],
      )).firstOrNull;
      if (row == null) throw const ReadingIssue('请选择一场已归档的个人梦境。');
      final date = DateTime.parse(row['night_date'] as String);
      final profile = await DreamProfile.load(
        db,
        days: days == 0 ? null : days + 1,
        now: DateTime(date.year, date.month, date.day, 12),
      );
      final names = await db.query(
        "SELECT display_name FROM people WHERE display_name IS NOT NULL",
      );
      final logs = await db.query(
        "SELECT * FROM pre_sleep_logs WHERE log_date BETWEEN ? AND ?",
        [profile.start ?? '0000-01-01', profile.end],
      );
      return (
        profile.current.dreams,
        [for (final n in names) n['display_name'] as String],
        {
          for (final l in logs)
            l['log_date'] as String: MiscRepository.mapPreSleep(l),
        },
      );
    });
    final (pool, names, logs) = snapshot;
    final anchor = pool.where((d) => d.id == id).firstOrNull;
    if (anchor == null || anchor.text.isEmpty)
      throw const ReadingIssue('这场梦还没有可用原文。');
    String clean(String s) => Redactor.apply(s, knownPeople: names).text;
    bool safe(String text) =>
        SafetyGateway.evaluateLocal(text).level.allowsGeneration;
    bool safeDream(ProfileDream d) =>
        safe([d.text, ...d.symbols.keys].join('\n'));
    if (!safeDream(anchor))
      throw const ReadingIssue(
        '这场梦包含需要谨慎对待的片段，本次暂停生成。仍可查看原梦、修改或补充记录。',
        care: true,
      );
    final history = pool
        .where(
          (d) =>
              d.night.compareTo(anchor.night) < 0 &&
              d.text.isNotEmpty &&
              safeDream(d),
        )
        .toList();
    final profile = ProfilePeriod(history);
    final items = <String, ReadingSource>{};
    final choices = <String>{};
    void add(ReadingSource s, {bool initial = true}) {
      items[s.key] = s;
      if (initial) choices.add(s.key);
    }

    final aliasRows = await kb.query(
      'SELECT c.name,c.id,a.alias_norm FROM kb_concepts c JOIN kb_aliases a ON a.concept_id=c.id ORDER BY length(a.alias_norm) DESC,c.name',
    );
    // 保留最长的连续词组。火车、海报等词里的单字不能抢走完整词的位置。
    final dictionary = <String, String>{};
    for (final row in aliasRows) {
      final term = row['alias_norm'] as String, name = row['name'] as String;
      if (term == name || !dictionary.containsKey(term))
        dictionary[term] = name;
    }
    Set<String> motifs(ProfileDream d) {
      final out = <String>{};
      for (final tag in d.symbols.keys) {
        out.add(dictionary[KbDatabase.normalize(tag)] ?? tag);
      }
      final text = KbDatabase.normalize(d.text);
      final occupied = <int>{};
      for (final m in dictionary.entries) {
        if (m.key.isEmpty ||
            m.key.length == 1 &&
                const {
                  '信',
                  '火',
                  '山',
                  '云',
                  '门',
                  '马',
                  '雪',
                  '花',
                  '树',
                }.contains(m.key) &&
                out.isNotEmpty)
          continue;
        final i = text.indexOf(m.key);
        if (i < 0 || occupied.contains(i)) continue;
        if (m.key.length == 1 && m.key == '海' && text.startsWith('海报', i))
          continue;
        out.add(m.value);
        if (out.length >= 10) break;
        for (int j = i; j < i + m.key.length; j++) {
          occupied.add(j);
        }
      }
      return out;
    }

    final keys = motifs(anchor);
    final ranked = <({ProfileDream dream, List<String> shared, int score})>[];
    for (final d in history.take(1500)) {
      final common = keys.intersection(motifs(d)).toList();
      if (common.isEmpty) continue;
      final score = common.fold<int>(
        0,
        (s, v) =>
            s +
            (d.symbols.containsKey(v) ? 4 : 2) +
            (anchor.symbols.containsKey(v) ? 3 : 1),
      );
      // A familiar person in a shared scene is a stronger match than a
      // generic object. The people list stays local and is not sent as a field.
      final sharedPerson = anchor.people
          .intersection(d.people)
          .any(
            (name) =>
                name.trim().length > 1 &&
                !{'某人', '陌生人', '未知', '同学'}.contains(name),
          );
      final sameMood = anchor.mood != null && anchor.mood == d.mood;
      ranked.add((
        dream: d,
        shared: common,
        score: score + (sharedPerson ? 8 : 0) + (sameMood ? 1 : 0),
      ));
    }
    ranked.sort((a, b) {
      final diff = b.score.compareTo(a.score);
      if (diff != 0) return diff;
      final t = b.dream.night.compareTo(a.dream.night);
      return t != 0 ? t : b.dream.id.compareTo(a.dream.id);
    });
    void dream(String key, ProfileDream d, List<String> shared) {
      final tags = d.symbols.keys.take(7).join('、');
      var fragment = d.text;
      if (key != 'P1' && fragment.length > 200) {
        final match = shared
            .map((v) => d.symbols[v]?.isNotEmpty == true ? d.symbols[v]! : v)
            .where(fragment.contains)
            .firstOrNull;
        final ix = match == null ? 0 : fragment.indexOf(match);
        if (ix > 65)
          fragment =
              '…' +
              fragment
                  .substring(ix - 60)
                  .replaceFirst(RegExp(r'^[\uDC00-\uDFFF]'), '');
      }
      final cleaned = clean(fragment);
      final text = [
        excerpt(cleaned, key == 'P1' ? 850 : 220),
        if (d.mood != null)
          '情绪 ${d.mood!.label}${d.intensity == null ? '' : ' ${d.intensity}/5'}',
        if (tags.isNotEmpty) '${d.literal ? '原文候选' : '意象'} ${clean(tags)}',
        if (d.interrupted) '梦中途结束',
        if (d.lucid) '清醒梦',
      ].join('\n');
      add(
        ReadingSource(
          key,
          d.name,
          text,
          dream: d,
          stamp: '${d.id}/${d.revision}/${d.night}',
          dependencies: ['d${d.id}'],
          reason: shared.isEmpty
              ? d.night
              : '${d.night} · 共同线索 ${shared.take(3).join("、")}',
        ),
      );
    }

    void day(String key, String parent, ProfileDream d, {bool initial = true}) {
      final l = logs[d.night];
      if (l == null) return;
      String? field(String? s) =>
          s == null || s.trim().isEmpty ? null : s.trim();
      final highlight = field(l.highlight) ?? field(l.dayResidue);
      final residue = field(l.dayResidue);
      final text = [
        if (highlight != null) '印象最深的事 $highlight',
        if (residue != null &&
            residue != highlight &&
            residue != field(l.highlightDetail))
          '当天其他经历 $residue',
        if (field(l.highlightDetail) != null) '补充 ${l.highlightDetail}',
        if (field(l.highlightEmotion) != null)
          '当时情绪 ${l.highlightEmotion}${l.highlightIntensity == null ? '' : ' ${l.highlightIntensity}/5'}',
        if (l.stress != null) '压力 ${l.stress}/5',
        if (field(l.caffeine) != null) '咖啡因 ${l.caffeine}',
        if (field(l.exercise) != null) '运动 ${l.exercise}',
        if (field(l.incubationGoal) != null) '睡前愿望 ${l.incubationGoal}',
        if (l.morningSleepQuality != null)
          '晨起补填的睡眠感受 ${l.morningSleepQuality}/5',
      ].join(' · ');
      if (text.isEmpty || !safe(text)) return;
      add(
        ReadingSource(
          key,
          l.isBackfilled ? '醒后补记' : '睡前打点',
          '${key == "D0" ? "本梦" : "旧梦专用"}${l.isBackfilled ? "醒后补记，不能视为事前记录" : "当晚打点"} · ${excerpt(clean(text), 380)}',
          log: l,
          reason: l.logDate,
          parent: parent,
          dependencies: ['s${l.id}'],
          stamp: '${l.id}/${l.revision}',
        ),
        initial: initial,
      );
    }

    dream('P1', anchor, []);
    if (profile.enough) {
      bool related(ProfileGroup g) =>
          keys.contains(dictionary[KbDatabase.normalize(g.name)] ?? g.name);
      final recurrent = [
        ...profile.recurring.where(related),
        ...profile.recurring.where((g) => !related(g)),
      ].take(3);
      // A co-occurrence must be supported by a dream containing BOTH tags.
      final pairs = profile.duets
          .where(
            (g) => g.name
                .split(' · ')
                .every((name) => anchor.symbols.containsKey(name)),
          )
          .take(2);
      final stats = [
        '此前${days == 0 ? "全部" : "$days 夜内"} · ${profile.count} 场 · ${profile.nights} 夜 · ${profile.title}',
        '${profile.feelingCount} 场有情绪标签。${profile.moods.take(3).map((m) => "${m.name} ${m.dreams.length} 场").join("、")}',
        for (final r in recurrent)
          '${r.name} · ${r.dreams.length} 场 / ${ProfilePeriod.nightsOf(r.dreams)} 夜${_feelings(r.dreams)}',
        for (final pair in pairs) '同场出现 ${pair.name} · ${pair.dreams.length} 场',
        if (pairs.isEmpty) '未找到本梦意象跨夜重复的组合',
      ].join('\n');
      add(
        ReadingSource(
          'A1',
          '梦境画像',
          clean(stats),
          members: history,
          reason: '排除本夜 · 仅发统计',
          dependencies: [for (final d in history) 'd${d.id}'],
          stamp: history.map((e) => '${e.id}/${e.revision}').join(','),
        ),
      );
    }
    day('D0', 'P1', anchor);
    final nights = <String>{};
    // Keep the strongest match first, then cover different motifs where possible.
    final covered = <String>{};
    while (ranked.isNotEmpty && nights.length < 3) {
      final r = ranked.firstWhere(
        (candidate) => candidate.shared.any((s) => !covered.contains(s)),
        orElse: () => ranked.first,
      );
      nights.add(r.dream.night);
      covered.addAll(r.shared);
      ranked.removeWhere((candidate) => candidate.dream.night == r.dream.night);
      final n = nights.length;
      dream('H$n', r.dream, r.shared);
      day('D$n', 'H$n', r.dream, initial: false);
    }
    final cards = await _library(anchor, keys, pinned);
    int k = 0, b = 0;
    final opened = <String>{};
    for (final c in cards) {
      final direct = c.canSupportAiClaim;
      final key = direct ? 'K${++k}' : 'B${++b}';
      final topic = c.conceptName ?? '';
      // Historical accounts are available for deliberate comparison. When
      // they are the only verified match, the user can still opt in.
      final initial =
          c.id == pinned ||
          (c.kind != 'astrology' &&
              c.kind != 'psych_history' &&
              opened.add(direct ? 'k_${c.kind}' : 'b') &&
              (direct ? k <= 3 : b <= 2));
      final text = [
        c.title,
        excerpt(c.statement, 240),
        if (direct &&
            c.evidences.any(
              (e) =>
                  e.role == 'support' &&
                  e.evidenceState == 'verbatim' &&
                  (e.quote ?? '').isNotEmpty,
            ))
          '原句 · ${excerpt(c.evidences.firstWhere((e) => e.role == "support" && e.evidenceState == "verbatim" && (e.quote ?? "").isNotEmpty).quote!, 90)}',
      ].join('\n');
      add(
        ReadingSource(
          key,
          c.title,
          text,
          card: c,
          reason: '$topic · ${c.kindLabel} · ${direct ? "可引用" : "仅提问"}',
        ),
        initial: initial,
      );
    }
    return ReadingPlan(
      anchor,
      days,
      pinned,
      items,
      choices,
      profile.count,
      profile.nights,
      keys.toList(),
      kb.releaseVersion,
    );
  }

  static String _feelings(List<ProfileDream> data) {
    final groups = ProfilePeriod(data).moods.take(2);
    return groups.isEmpty
        ? ''
        : '，' + groups.map((g) => '${g.name} ${g.dreams.length} 场').join('、');
  }

  Future<List<KbCard>> _library(
    ProfileDream d,
    Set<String> tags,
    String? pinned,
  ) async {
    final candidates = <String, KbCard>{};
    final hits = await kb.search(d.text, limit: 50);
    final names = <String>{
      for (final h in hits.where((h) => h.score >= 90))
        if (h.card.conceptName != null) h.card.conceptName!,
      ...tags,
      for (final h in hits.where((h) => h.score > 72))
        if (h.card.conceptName != null) h.card.conceptName!,
    };
    if (pinned != null) {
      final chosen = await kb.card(pinned);
      if (chosen != null && chosen.evidenceState != 'category')
        candidates[chosen.id] = chosen;
    }
    for (final name in names.take(8)) {
      final rows = await kb.query("SELECT id FROM kb_concepts WHERE name=?", [
        name,
      ]);
      if (rows.isEmpty) continue;
      for (final c in await kb.cardsOfConcept(rows.first['id'] as String)) {
        if (c.evidenceState == 'category') continue;
        candidates[c.id] = c;
      }
    }
    // 先轮流取各领域，再补不同意象的材料。目录记录始终不进提示词。
    final selected = <String, KbCard>{};
    if (candidates[pinned] != null) selected[pinned!] = candidates[pinned]!;
    for (final direct in [true, false]) {
      final group = candidates.values.where(
        (c) => c.canSupportAiClaim == direct,
      );
      final kinds = <String>{};
      final seenTopics = <String>{};
      for (final pass in [0, 1, 2]) {
        for (final c in group) {
          if (selected.values
                  .where((e) => e.canSupportAiClaim == direct)
                  .length >=
              (direct ? 5 : 7))
            break;
          if (pass == 0 && !kinds.add(c.kind)) continue;
          if (pass == 1 && !seenTopics.add(c.conceptName ?? '')) continue;
          seenTopics.add(c.conceptName ?? '');
          selected[c.id] = c;
        }
      }
    }
    return selected.values.toList();
  }

  Future<void> verify(ReadingPlan plan, Set<String> selected) async {
    final newer = await load(
      plan.anchor.id,
      days: plan.days,
      pinned: plan.pinned,
    );
    if (newer.digest(selected) != plan.digest(selected))
      throw const ReadingIssue('梦、画像、打点或资料已经更新。请刷新材料后重新生成。');
  }

  Future<void> save(ReadingPlan plan, Set<String> chosen, String output) async {
    await db.transaction(() async {
      await verify(plan, chosen);
      final inputs = plan.pick(chosen);
      final deps = inputs.values.expand((s) => s.dependencies).toSet();
      await db.run(
        '''INSERT OR REPLACE INTO guided_readings(dream_id,days,pinned,selection,fingerprint,dependencies,result,created_at)
       VALUES(?,?,?,?,?,?,?,?)''',
        [
          plan.anchor.id,
          plan.days,
          plan.pinned,
          jsonEncode(inputs.keys.toList()),
          plan.digest(chosen),
          '|${deps.join("|")}|',
          output,
          DreamTime.nowIso(),
        ],
      );
    });
  }

  Future<Map<String, Object?>?> saved(int id) async => (await db.query(
    'SELECT * FROM guided_readings WHERE dream_id=?',
    [id],
  )).firstOrNull;
  Future<void> forget(int id) =>
      db.run('DELETE FROM guided_readings WHERE dream_id=?', [id]);
}
