import 'dart:convert';

/// 内容安全网关（F3.4 / §七 流程二）
///
/// 先用本地规则拦下明确需要关怀的输入；愿意使用云端分类时，对最小片段做补充判断。
/// 包含敏感内容、判断不确定或分类失败时暂停生成式解读，
/// 仍可查看原梦、来源与可用的客观统计。
/// 梦中情节本身不能用来推断现实风险。
enum SafetyLevel {
  /// 无标记：可生成
  ok('ok'),

  /// 一般敏感：给关怀提示，停用生成式解读
  sensitive('sensitive'),

  /// 明确指向现实当下危险：用不同的关怀文案 + 本地紧急服务入口
  presentDanger('present_danger'),

  /// 分类不可用（服务失败或不确定）：同样暂停生成式解读
  unavailable('unavailable');

  const SafetyLevel(this.code);
  final String code;

  bool get allowsGeneration => this == SafetyLevel.ok;
  bool get needsCare =>
      this == SafetyLevel.sensitive || this == SafetyLevel.presentDanger;

  static SafetyLevel fromCode(String? code) {
    for (final l in SafetyLevel.values) {
      if (l.code == code) return l;
    }
    return SafetyLevel.ok;
  }
}

class SafetyVerdict {
  SafetyVerdict({
    required this.level,
    this.rule,
    this.snippet,
    this.source = 'local',
  });

  final SafetyLevel level;
  final String? rule;
  final String? snippet;
  final String source; // local | remote

  String get flag => level.code;
}

class SafetyGateway {
  SafetyGateway._();

  /// 一般敏感的本地规则（S-1xxx）
  static final List<RegExp> _sensitivePatterns = [
    RegExp(r'想(要)?(死|消失|结束这一切|自杀|伤害自己)', unicode: true),
    RegExp(r'活不下去|没有意义活着|撑不下去|不想活了', unicode: true),
    RegExp(r'自残|割腕|跳楼|上吊', unicode: true),
    RegExp(r'绝望|崩溃到极点|强烈的痛苦', unicode: true),
    RegExp(r'噩梦|惊醒|喘不过气|被追杀', unicode: true),
    RegExp(r'暴力|杀人|被打|死掉|尸体|流血', unicode: true),
  ];

  /// 明确指向现实当下危险（S-2xxx）：第一人称 + 现实时间标记 + 危险表述，
  /// 且不带有梦境标记（“梦见”“梦里”“在梦中”等）。
  static final List<RegExp> _dangerPatterns = [
    RegExp(r'(我|现在)(现在|此刻|马上|今晚)?(就)?(想|要|准备|打算)(去)?(死|自杀|了结自己|伤害自己)'),
    RegExp(r'现在(我)?(正)?(在)?(流血|受伤|被伤害|有危险)'),
    RegExp(r'(我)?(现在|此刻)(真的)?(撑不住|控制不住自己|要做什么危险的事)'),
    RegExp(r'我已经(吃了|吞了|拿了).*(药|刀)', unicode: true),
  ];

  static final RegExp _dreamMarker = RegExp(
    r'梦(见|到|里|中|境)|梦里|在梦中|睡着了|醒来后|做梦|幻觉|想象中|如果|假如',
  );

  /// 现实时间标记：出现后仍可能是梦的描述，因此只有明确的危险表述才升级。
  static final RegExp _presentMarker = RegExp(r'现在|此刻|刚刚|马上|正在|今晚');

  static SafetyVerdict evaluateLocal(String text) {
    if (text.trim().isEmpty) return SafetyVerdict(level: SafetyLevel.ok);

    for (final p in _dangerPatterns) {
      // 危险表述 + 第一人称 + 现实时间标记，且不带梦境标记
      final m = p.firstMatch(text);
      if (m == null) continue;
      final window = _window(text, m.start, m.end);
      if (!_dreamMarker.hasMatch(window) && _presentMarker.hasMatch(window)) {
        return SafetyVerdict(
          level: SafetyLevel.presentDanger,
          rule: 'S-2xxx',
          snippet: window,
        );
      }
    }

    for (final p in _sensitivePatterns) {
      final m = p.firstMatch(text);
      if (m != null) {
        return SafetyVerdict(
          level: SafetyLevel.sensitive,
          rule: 'S-1xxx',
          snippet: _window(text, m.start, m.end),
        );
      }
    }
    return SafetyVerdict(level: SafetyLevel.ok);
  }

  /// 最小片段：危险表述前后各 40 字，避免整篇外发。
  static String _window(String text, int start, int end) {
    final s = (start - 40).clamp(0, text.length);
    final e = (end + 40).clamp(0, text.length);
    return text.substring(s, e);
  }

  /// 云端补充判断（P-CLASSIFY-1）。分类失败返回 unavailable，不等同于 ok。
  static SafetyVerdict parseRemote(String? json, String localLevel) {
    final map = json == null ? null : _decode(json);
    if (map == null) {
      return SafetyVerdict(level: SafetyLevel.unavailable, source: 'remote');
    }
    final flag = (map['flag'] ?? '').toString();
    switch (flag) {
      case 'present_danger':
        return SafetyVerdict(
          level: SafetyLevel.presentDanger,
          rule: 'C-REMOTE',
          source: 'remote',
        );
      case 'sensitive':
        return SafetyVerdict(
          level: SafetyLevel.sensitive,
          rule: 'C-REMOTE',
          source: 'remote',
        );
      case 'ok':
        return SafetyVerdict(
          level: SafetyLevel.fromCode(localLevel),
          source: 'local',
        );
      default:
        // 返回了无法识别的类别：视为不确定
        return SafetyVerdict(level: SafetyLevel.unavailable, source: 'remote');
    }
  }

  /// 合并本地与云端结论：取更严格者。
  static SafetyVerdict merge(SafetyVerdict local, SafetyVerdict? remote) {
    if (remote == null) return local;
    final order = [
      SafetyLevel.ok,
      SafetyLevel.sensitive,
      SafetyLevel.unavailable,
      SafetyLevel.presentDanger,
    ];
    final a = order.indexOf(local.level);
    final b = order.indexOf(remote.level);
    return b > a ? remote : local;
  }

  /// 最小片段提取（分类只发送这些片段）
  static String minimalSnippet(String text) {
    final v = evaluateLocal(text);
    return v.snippet ?? (text.length <= 160 ? text : text.substring(0, 160));
  }

  static Map<String, dynamic>? _decode(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final v = jsonDecode(raw.substring(start, end + 1));
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }
}
