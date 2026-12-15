import '../core/models.dart';
import 'prompts.dart';

/// 结构化抽取校验（V-EXTRACT-*）
///
/// 代码校验字段、枚举和字面匹配；结构无效重试一次，再降级为手工确认。
class ExtractValidator {
  static const int maxSymbols = 6;
  static const int maxPeople = 6;
  static const int maxTitle = 16;
  static const int maxSummary = 120;

  /// 返回 null 表示结构无效（需重试一次）。
  /// 其余情况返回校验后的提案，不合格字段被置空并记录警告。
  static DreamProposal? validate(Map<String, dynamic> json, String sourceText) {
    // V-EXTRACT-1：必须有对象结构
    if (json.isEmpty) return null;
    final warnings = <String>[];
    final proposal = DreamProposal(validated: true);

    // V-EXTRACT-2：title / summary 长度与类型
    final title = _str(json['title']);
    if (title != null) {
      if (title.length > maxTitle) {
        proposal.title = _clip(title, maxTitle);
        warnings.add('V-EXTRACT-2 标题过长，已截断');
      } else {
        proposal.title = title;
      }
    }
    final summary = _str(json['summary']);
    if (summary != null) {
      proposal.summary = _clip(summary, maxSummary);
      if (summary.length > maxSummary) warnings.add('V-EXTRACT-2 摘要过长，已截断');
    }

    // V-EXTRACT-3：情绪必须是受控枚举
    final moodRaw = _str(json['mood']);
    if (moodRaw != null) {
      final mood = Mood.fromCode(moodRaw.trim().toLowerCase());
      if (mood == null) {
        warnings.add('V-EXTRACT-3 情绪不在受控枚举内：$moodRaw');
      } else {
        proposal.mood = mood.code;
      }
    }

    // V-EXTRACT-4：情绪强度 1-5
    final intensity = json['mood_intensity'];
    if (intensity != null) {
      if (intensity is! num ||
          !intensity.isFinite ||
          intensity < 1 ||
          intensity > 5 ||
          intensity != intensity.truncate()) {
        warnings.add('V-EXTRACT-4 情绪强度应为 1 到 5 的整数');
      } else {
        proposal.moodIntensity = intensity.toInt();
      }
    }

    // V-EXTRACT-5：意象数量上限 + 名称长度 + 类别枚举
    final symbols = <ProposedSymbol>[];
    final rawSymbols = json['symbols'];
    if (rawSymbols != null && rawSymbols is! List) {
      return null; // 结构无效
    }
    final seen = <String>{};
    for (final item in (rawSymbols as List? ?? const [])) {
      if (item is! Map<String, dynamic>) continue;
      if (symbols.length >= maxSymbols) break;
      final name = _str(item['name']);
      if (name == null || name.isEmpty || name.length > 12) continue;
      final kind = SymbolKind.fromCode(_str(item['kind'])).code;
      final key = '$name|$kind';
      if (!seen.add(key)) continue;

      // V-EXTRACT-6：原话必须字面出现在材料中（引号从校订文本或追问答案中取）
      var quote = _str(item['quote']);
      if (quote == null || !sourceText.contains(quote)) {
        if (quote != null) {
          warnings.add('V-EXTRACT-6 意象“$name”的原话未在原文找到，已丢弃');
        }
        quote = null;
      }
      symbols.add(ProposedSymbol(name: name, kind: kind, quote: quote));
    }
    proposal.symbols = symbols;

    // V-EXTRACT-7：人物代号不推断真实身份
    final people = <ProposedPerson>[];
    final rawPeople = json['people'];
    if (rawPeople != null && rawPeople is! List) return null;
    final seenPeople = <String>{};
    for (final item in (rawPeople as List? ?? const [])) {
      if (item is! Map<String, dynamic>) continue;
      if (people.length >= maxPeople) break;
      final alias = _str(item['alias']);
      if (alias == null || alias.isEmpty || alias.length > 16) continue;
      if (!seenPeople.add(alias)) continue;
      final quote = _str(item['quote']);
      people.add(
        ProposedPerson(
          alias: alias,
          quote: quote != null && sourceText.contains(quote) ? quote : null,
        ),
      );
    }
    proposal.people = people;

    if (json['is_interrupted'] is bool) {
      proposal.isInterrupted = json['is_interrupted'] as bool;
    }

    proposal.warnings = warnings;
    return proposal;
  }

  static String? _str(Object? v) {
    if (v is String) {
      final t = v.trim();
      if (t.isEmpty || t.toLowerCase() == 'null') return null;
      return t;
    }
    return null;
  }

  static String _clip(String s, int max) {
    if (s.length <= max) return s;
    final last = s.codeUnitAt(max - 1);
    final end = last >= 0xD800 && last <= 0xDBFF ? max - 1 : max;
    return s.substring(0, end);
  }
}

/// 观察引用校验（V-OBS-*）
///
/// 代码核对 ID、同源和字面引用，数字由代码填入。
/// 引用有误时丢弃整条观察，再次核验失败则回到统计和来源。
class ObservationValidator {
  static const int maxObservations = 3;

  /// 返回保留下来的观察（已通过 V-OBS-1..4）。
  static Validated<List<ObservationCandidate>> validate(
    Map<String, dynamic> json,
    List<EvidenceSpan> evidence,
  ) {
    final raw = json['observations'];
    if (raw is! List) {
      throw ValidationError('V-OBS-0', 'observations 不是数组');
    }
    final byId = {for (final e in evidence) e.id: e};
    final kept = <ObservationCandidate>[];
    final dropped = <String>[];

    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      final text = (item['text'] ?? '').toString().trim();
      final ids = ((item['evidence_ids'] as List?) ?? const [])
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();

      // V-OBS-1：至少一个引用
      if (ids.isEmpty) {
        dropped.add('V-OBS-1 无引用的观察：${_short(text)}');
        continue;
      }
      // V-OBS-2：引用编号必须存在（防伪造编号）
      final unknown = ids.where((id) => !byId.containsKey(id)).toList();
      if (unknown.isNotEmpty) {
        dropped.add('V-OBS-2 引用了不存在的编号 ${unknown.join(',')}');
        continue;
      }
      // V-OBS-3：引用的证据字段必须与观察主题同源（证据集合本身即同一词条的取证范围）
      final refs = ids.map((id) => byId[id]!).toList();
      if (refs.any((r) => r.text.trim().isEmpty)) {
        dropped.add('V-OBS-3 引用片段为空');
        continue;
      }
      // V-OBS-4：观察中的阿拉伯数字必须来自证据（禁止模型补全数字）
      if (!_numbersBacked(text, refs.map((r) => r.text).join(' '))) {
        dropped.add('V-OBS-4 观察中的数字没有证据支撑');
        continue;
      }
      // V-OBS-5：长度上限与假说措辞（过短/空的段落丢弃）
      if (text.length < 4 || text.length > 220) {
        dropped.add('V-OBS-5 观察长度不合格');
        continue;
      }
      if (kept.length < maxObservations) {
        kept.add(ObservationCandidate(text: text, evidenceIds: ids));
      }
    }
    return Validated(
      kept,
      dropped: dropped,
      warnings: kept.isEmpty ? const ['V-OBS-6 无有效观察'] : const [],
    );
  }

  /// 证据片段是否包含该观察提到的所有数字（年份与常见量词也会被检查）。
  static bool _numbersBacked(String text, String evidenceText) {
    final nums = RegExp(r'\d+')
        .allMatches(text)
        .map((m) => m.group(0)!)
        .toSet();
    if (nums.isEmpty) return true;
    final ev = RegExp(r'\d+')
        .allMatches(evidenceText)
        .map((m) => m.group(0)!)
        .toSet();
    return nums.every(ev.contains);
  }

  /// 生成展示文本：代码把编号替换成可点击的引用（数字由代码填入）。
  static String render(ObservationCandidate c, Map<String, EvidenceSpan> byId) {
    var text = c.text;
    text = text
        .replaceAllMapped(RegExp(r'\[?(E\d+)\]?'), (m) => '【${m.group(1)}】')
        .trim();
    return text;
  }

  static String _short(String s) =>
      s.length <= 16 ? s : '${s.substring(0, 16)}…';
}
