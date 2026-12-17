/// 脱敏（F5.2 / §七 流程三）
///
/// 本地先替换已知名称并提示用户处理未知身份信息。
/// 复核标准：姓名、学校单位、具体地址、联络信息，以及能让熟人认出当事人的组合线索。
class RedactionCategory {
  const RedactionCategory(this.code, this.label);
  final String code;
  final String label;

  static const person = RedactionCategory('person', '人物');
  static const place = RedactionCategory('place', '地点');
  static const org = RedactionCategory('org', '学校单位');
  static const contact = RedactionCategory('contact', '联络信息');
  static const combo = RedactionCategory('combo', '组合线索');
}

class RedactionHit {
  RedactionHit({
    required this.start,
    required this.end,
    required this.original,
    required this.replacement,
    required this.category,
  });

  final int start;
  final int end;
  final String original;
  final String replacement;
  final RedactionCategory category;
}

class RedactionResult {
  RedactionResult({
    required this.text,
    required this.hits,
    required this.comboBanners,
  });

  /// 替换后的文本（预览基于最终文案快照）。
  final String text;
  final List<RedactionHit> hits;

  /// 组合线索提示（无法自动替换，需要用户判断）。
  final List<String> comboBanners;

  bool get hasHits => hits.isNotEmpty;
  bool get hasCombo => comboBanners.isNotEmpty;

  int get count => hits.length;
  Set<String> get types => hits.map((h) => h.category.code).toSet();

  /// 复核后预览是否仍有疑似项（用于锁定分享按钮）。
  bool get pendingReview => hasCombo;
}

class Redactor {
  Redactor._();

  static final RegExp _phone = RegExp(r'1[3-9]\d{9}');
  static final RegExp _idCard = RegExp(r'\b\d{17}[\dXx]\b');
  static final RegExp _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+');
  static final RegExp _building = RegExp(
    r'([\u4e00-\u9fa5A-Za-z0-9]{1,8})(教学楼|宿舍楼|宿舍|实验楼|图书馆|食堂|公寓|小区|大厦)',
  );
  static final RegExp _school = RegExp(
    r'([\u4e00-\u9fa5]{2,8})(大学|学院|中学|高中|附中|小学)',
  );
  static final RegExp _address = RegExp(
    r'([\u4e00-\u9fa5]{1,6}(省|市|区|县|镇|街道|(?<!迷)路|街|号|栋|楼(?!梯))){2,}',
  );
  static final RegExp _schoolClass = RegExp(
    r'([一二三四五六七八九十\d]{1,3})(年级|班|系)|([\u4e00-\u9fa5]{2,6})(专业)',
  );

  /// 已知人物代号：可自动替换为“某人”。
  static RedactionResult apply(
    String text, {
    List<String> knownPeople = const [],
    List<String> knownPlaces = const [],
  }) {
    final hits = <RedactionHit>[];

    // 已知人名优先处理：人名的敏感度高于通用地点词，
    // 且用户最需要先看到"谁被替换了"。
    var masked = text;
    final people =
        knownPeople
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
          ..sort((a, b) => b.length.compareTo(a.length));
    for (final name in people) {
      masked = _replaceLiteral(
        masked,
        name,
        '某人',
        RedactionCategory.person,
        hits,
      );
    }

    // 联系方式与证件
    masked = _maskPattern(
      masked,
      _idCard,
      '身份证',
      RedactionCategory.contact,
      hits,
    );
    masked = _maskPattern(
      masked,
      _phone,
      '电话',
      RedactionCategory.contact,
      hits,
    );
    masked = _maskPattern(
      masked,
      _email,
      '邮箱',
      RedactionCategory.contact,
      hits,
    );
    masked = _maskPattern(
      masked,
      _address,
      '地址',
      RedactionCategory.place,
      hits,
    );
    masked = _maskPattern(masked, _school, '学校', RedactionCategory.org, hits);

    // 已知地名（来自用户输入），同样按长度降序避免子串覆盖。
    final places =
        knownPlaces
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
          ..sort((a, b) => b.length.compareTo(a.length));
    for (final p in places) {
      masked = _replaceLiteral(masked, p, '某地', RedactionCategory.place, hits);
    }

    // 通用地点与组合线索
    masked = _maskPattern(
      masked,
      _building,
      '地点',
      RedactionCategory.place,
      hits,
    );
    masked = _maskPattern(
      masked,
      _schoolClass,
      '年级',
      RedactionCategory.combo,
      hits,
    );

    // 组合线索：在相似时间、具体地点与人物同时出现时提示用户复核。
    final combos = <String>[];
    // Retain combination warnings when a generic building name is preserved.
    final hasPlace =
        RegExp(r'某地|某楼|某大厦|地址').hasMatch(masked) || _building.hasMatch(masked);
    if (RegExp(r'[一二三四五六七八九十两\d]+(点|点钟|时半?)').hasMatch(masked) && hasPlace) {
      combos.add('时间与具体地点同时出现，熟人可能据此推测当事人');
    }
    if (RegExp(r'某人').hasMatch(masked) && hasPlace) {
      combos.add('人物与地点同时出现，请确认不会让熟人认出当事人');
    }
    if (RegExp(r'老师|辅导员|班长|室友|同桌|男朋友|女朋友').hasMatch(masked)) {
      combos.add('出现了可指认的关系称谓，请自行判断是否保留');
    }
    return RedactionResult(text: masked, hits: hits, comboBanners: combos);
  }

  /// 仅做检测，不替换（用于检测异常时提示用户）。
  static List<RedactionHit> detect(String text) => apply(text).hits;

  static String _maskPattern(
    String text,
    RegExp pattern,
    String label,
    RedactionCategory cat,
    List<RedactionHit> hits,
  ) {
    final matches = pattern.allMatches(text).toList();
    if (matches.isEmpty) return text;
    final buffer = StringBuffer();
    var cursor = 0;
    for (final m in matches) {
      if (m.start < cursor) continue;
      // Generic phrases such as 在图书馆 do not identify a specific building.
      // Known places have already been masked by the time we reach this pass.
      if (pattern == _building &&
          !text.contains('某人') &&
          const {
            '在',
            '我在',
            '走进',
            '来到',
            '我走进',
            '我来到',
            '回到',
            '回了',
            '从',
            '去',
            '我去',
          }.contains(m[1]))
        continue;
      buffer.write(text.substring(cursor, m.start));
      final original = m.group(0)!;
      final replacement = '某$label';
      hits.add(
        RedactionHit(
          start: m.start,
          end: m.end,
          original: original,
          replacement: replacement,
          category: cat,
        ),
      );
      buffer.write(replacement);
      cursor = m.end;
    }
    buffer.write(text.substring(cursor));
    return buffer.toString();
  }

  static String _replaceLiteral(
    String text,
    String literal,
    String replacement,
    RedactionCategory cat,
    List<RedactionHit> hits,
  ) {
    var out = text;
    var from = 0;
    while (true) {
      final idx = out.indexOf(literal, from);
      if (idx < 0) break;
      hits.add(
        RedactionHit(
          start: idx,
          end: idx + literal.length,
          original: literal,
          replacement: replacement,
          category: cat,
        ),
      );
      out = out.replaceRange(idx, idx + literal.length, replacement);
      from = idx + replacement.length;
    }
    return out;
  }
}
