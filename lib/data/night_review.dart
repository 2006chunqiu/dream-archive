import '../core/models.dart';
import '../core/time.dart';
import 'dream_repository.dart';

class NightReview {
  NightReview(this.keys, this.dreams, this.images, this.notes);
  final List<String> keys;
  final List<Dream> dreams;
  final Map<String, Set<int>> images;
  final Map<String, String> notes;

  List<int> get counts => [
    for (final k in keys) dreams.where((d) => d.nightDate == k).length,
  ];
  int get nights => counts.where((c) => c > 0).length;
  Map<String, int> get moods {
    final m = <String, int>{};
    for (final d in dreams) {
      final label = d.moodEnum?.label;
      if (label != null) m[label] = (m[label] ?? 0) + 1;
    }
    return m;
  }

  List<Dream> matching({String? key, String? image, String? mood}) => dreams
      .where(
        (d) =>
            (key == null || d.nightDate == key) &&
            (image == null || images[image]?.contains(d.id) == true) &&
            (mood == null || d.moodEnum?.label == mood),
      )
      .toList();
  static Future<NightReview> load(DreamRepository repo, DateTime last) async {
    final keys = [
      for (int i = 6; i >= 0; i--)
        DreamTime.dateKey(DateTime(last.year, last.month, last.day - i)),
    ];
    final args = [keys.first, keys.last];
    final dreams = await repo.list(
      readyOnly: true,
      fromDate: keys.first,
      toDate: keys.last,
      limit: -1,
    );
    final rows = await repo.db.query('''
    SELECT s.name, d.id FROM dream_symbols ds JOIN symbols s ON s.id=ds.symbol_id
    JOIN dreams d ON d.id=ds.dream_id WHERE d.status='ready' AND d.is_sample=0
    AND d.night_date BETWEEN ? AND ? ORDER BY s.name,d.id''', args);
    final images = <String, Set<int>>{};
    for (final row in rows) {
      (images[row['name'] as String] ??= <int>{}).add(row['id'] as int);
    }
    final ranked = images.entries.toList()
      ..sort((a, b) {
        final order = b.value.length.compareTo(a.value.length);
        return order == 0 ? a.key.compareTo(b.key) : order;
      });
    final events = await repo.db.query("""
    SELECT log_date, COALESCE(NULLIF(trim(highlight),''),trim(day_residue),'') AS detail
    FROM pre_sleep_logs WHERE log_date BETWEEN ? AND ?""", args);
    return NightReview(keys, dreams, Map.fromEntries(ranked), {
      for (final row in events)
        if (row['detail'] != '')
          row['log_date'] as String: row['detail'] as String,
    });
  }
}
