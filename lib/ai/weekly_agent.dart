import 'dart:convert';

import '../data/night_review.dart';
import 'prompts.dart';

/// The planner sees only aggregate counts. Tool names, budget and displayed
/// facts are owned by the client. No dream text or arbitrary model prose.
class WeeklyAgent {
  WeeklyAgent(this.review);
  final NightReview review;
  static const tools = {
    'rhythm': '记录节奏',
    'moods': '情绪分布',
    'repeat': '意象重复',
    'finish': '完成周报',
  };
  static const prompt =
      '你是只读周报编排员。每次只从 available 中选一个未执行的工具，只返回 {"tool":"工具英文名"}。rhythm 查每夜场数，moods 查情绪频次，repeat 查按出现频次排序的匿名意象次数。根据已有结果优先选值得关注的角度。查到至少两项后可选 finish。禁止其他输出。';
  final steps = <String>[];
  final facts = <String>[];
  String reason = '未开始';
  Future<void> run(
    Future<String> Function(String input) decide,
    bool Function() active,
  ) async {
    final stats = <String, Object>{};
    final ranks = review.images.values.map((x) => x.length).toList()
      ..sort((a, b) => b.compareTo(a));
    final moods = review.moods.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (var i = 0; i < 4; i++) {
      if (!active()) {
        reason = '已取消';
        return;
      }
      final available = [
        for (final k in tools.keys)
          if (!steps.contains(k) && (k != 'finish' || facts.length >= 2)) k,
      ];
      final raw = await decide(
        jsonEncode({
          'count': review.dreams.length,
          'nights': review.nights,
          'available': available,
          'results': stats,
        }),
      );
      if (!active()) {
        reason = '已取消';
        return;
      }
      final action = extractJsonObject(raw)?['tool'];
      if (action is! String || !available.contains(action)) {
        reason = '工具请求无效';
        return;
      }
      steps.add(action);
      switch (action) {
        case 'rhythm':
          stats[action] = review.counts;
          facts.add(
            '${review.nights} 夜留下 ${review.dreams.length} 场梦，逐夜为 ${review.counts.join("、")} 场。',
          );
        case 'moods':
          stats[action] = review.moods;
          facts.add(
            moods.isEmpty
                ? '这七夜未标注情绪。'
                : '已标注的情绪中，${moods.take(3).map((e) => "${e.key}有${e.value}场").join("，")}。',
          );
        case 'repeat':
          stats[action] = ranks.take(6).toList();
          final repeated = ranks.where((n) => n >= 2).length;
          facts.add(
            repeated == 0
                ? '没有跨梦重复的已标注意象。'
                : '有 $repeated 个意象出现在多场梦里，最高出现于 ${ranks.first} 场梦。',
          );
        case 'finish':
          reason = '周报已生成';
          return;
      }
    }
    reason = '达到调用上限';
  }
}
