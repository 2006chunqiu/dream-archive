/// 时间与日期工具。
///
/// 约定（需求文档 §六）：时间戳存 UTC；`night_date` 保留用户确认的本地夜晚日期。
class DreamTime {
  DreamTime._();

  static String iso(DateTime dt) => dt.toUtc().toIso8601String();

  static String nowIso() => iso(DateTime.now());

  /// 本地日期键 `yyyy-mm-dd`，用于 night_date / log_date。
  static String dateKey(DateTime local) {
    final s = (local.month < 10 ? '0' : '') + local.month.toString();
    final d = (local.day < 10 ? '0' : '') + local.day.toString();
    return '${local.year}-$s-$d';
  }

  static String todayKey() => dateKey(DateTime.now());

  static DateTime parseOrNow(String? iso) {
    if (iso == null || iso.isEmpty) return DateTime.now();
    final parsed = DateTime.tryParse(iso);
    return (parsed ?? DateTime.now()).toLocal();
  }

  static String dateFromKey(String key) {
    final p = DateTime.tryParse(key);
    return p == null ? key : '${p.month}月${p.day}日';
  }

  static String weekday(DateTime local) {
    const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return names[local.weekday - 1];
  }

  /// 早晨场景：5 点前仍算“昨晚的梦”。
  static DateTime nightOf(DateTime local) =>
      local.hour < 5 ? local.subtract(const Duration(days: 1)) : local;

  static String greeting(DateTime local) {
    final h = local.hour;
    if (h < 5) return '夜深了';
    if (h < 11) return '今天早上';
    if (h < 14) return '午间';
    if (h < 18) return '今天下午';
    return '今晚';
  }

  static String friendly(DateTime local, {DateTime? now}) {
    final ref = nightOf(now ?? DateTime.now());
    final target = nightOf(local);
    final diff = DateTime(
      ref.year,
      ref.month,
      ref.day,
    ).difference(DateTime(target.year, target.month, target.day)).inDays;
    final hm =
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    if (diff == 0) return '今天 $hm';
    if (diff == 1) return '昨天 $hm';
    if (diff == 2) return '前天 $hm';
    if (local.year == (now ?? DateTime.now()).year) {
      return '${local.month}月${local.day}日';
    }
    return '${local.year}年${local.month}月${local.day}日';
  }

  static String clock(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  static String mmssFromMs(int ms) => clock(Duration(milliseconds: ms));
}
