import 'dream_profile.dart';

/// Distinct nights, not the number of dreams, form the denominator.
/// Null = no reported context or outside the two comparison groups.
enum Factor {
  coffee('咖啡', '有咖啡', '无咖啡'),
  sport('运动', '有运动', '无运动'),
  stress('压力', '压力高', '压力低'),
  feeling('日间感受', '紧张', '平静');

  const Factor(this.label, this.high, this.low);
  final String label, high, low;
  bool? group(ProfileDream d) {
    bool? option(String? v, List<String> active) => v == '无'
        ? false
        : active.contains(v)
        ? true
        : null;
    return switch (this) {
      coffee => option(d.caffeine, ['1 杯', '2 杯', '3 杯以上']),
      sport => option(d.exercise, ['轻度', '中等', '较强']),
      stress =>
        const [4, 5].contains(d.stress)
            ? true
            : const [1, 2].contains(d.stress)
            ? false
            : null,
      feeling =>
        d.dayMood == '紧张'
            ? true
            : d.dayMood == '平静'
            ? false
            : null,
    };
  }
}

class DayGroup {
  DayGroup(this.items, this.theme);
  final List<ProfileDream> items;
  final String theme;
  late final hits = items.where((d) => d.symbols.containsKey(theme)).toList();
  late final n = ProfilePeriod.nightsOf(items);
  late final k = ProfilePeriod.nightsOf(hits);
  double get rate => n == 0 ? 0 : k / n;
  static DayGroup select(
    ProfilePeriod p,
    String theme,
    Factor factor,
    bool high,
  ) => DayGroup(p.dreams.where((d) => factor.group(d) == high).toList(), theme);
}
