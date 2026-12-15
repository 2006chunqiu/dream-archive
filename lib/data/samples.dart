import '../core/models.dart';
import '../core/time.dart';
import 'dream_repository.dart';
import 'settings_repository.dart';

/// 示例梦（F7.3 / 初次运行与展示数据）
///
/// 每条示例明确标记（is_sample=1 / scope=sample），
/// 默认从个人统计、检索上下文和周报中排除；可一键清除。
class SampleLibrary {
  SampleLibrary(this.dreams, this.settings);
  final DreamRepository dreams;
  final SettingsRepository settings;

  static const List<
    ({
      String title,
      String text,
      String mood,
      int intensity,
      List<String> symbols,
      String? place,
    })
  >
  _seeds = [
    (
      title: '循环楼梯',
      text:
          '我在一栋旧楼里找出口，走了很久，还是同一层。楼梯拐角有一盏一直在闪的灯，'
          '我数了很多次台阶，每次都数不对。楼梯下面站着同学 A，她没有说话。',
      mood: 'tense',
      intensity: 4,
      symbols: ['楼梯', '旧楼', '灯', '同学 A'],
      place: null,
    ),
    (
      title: '雨里的站台',
      text:
          '我在一个车站等车，站台全是水。楼梯通向地下，走下去是另一段楼梯，'
          '我听见有人喊我的代号，回头没有人。雨一直没停。',
      mood: 'sad',
      intensity: 3,
      symbols: ['楼梯', '车站', '雨', '站台'],
      place: '车站',
    ),
    (
      title: '图书馆的猫',
      text:
          '图书馆最里面有一扇窗，窗台趴着一只很大的灰猫。它看着窗外，'
          '窗外是楼梯和一片很亮的天。我想摸它，猫把头转开了。',
      mood: 'calm',
      intensity: 2,
      symbols: ['图书馆', '猫', '窗'],
      place: '图书馆',
    ),
    (
      title: '跑步的操场',
      text:
          '我在操场跑步，跑到一半发现操场其实是一座楼梯围成的圈。'
          '我一直在往上跑，越跑越轻，风里有粉笔和面包的味道。',
      mood: 'wonder',
      intensity: 4,
      symbols: ['操场', '楼梯', '跑步', '风'],
      place: '操场',
    ),
    (
      title: '迟到的考试',
      text:
          '考试铃响了，我找不到考场。走廊尽头的楼梯变成了电梯，电梯里全是认识的人，'
          '没有人告诉我几点考试。我很着急，却走不动。',
      mood: 'confused',
      intensity: 3,
      symbols: ['考试', '楼梯', '电梯', '教室'],
      place: null,
    ),
  ];

  Future<int> loadIfNeeded() async {
    if (await settings.getBool('samples_loaded')) {
      final existing = await dreams.list(includeSample: true);
      if (existing.any((d) => d.isSample)) return 0;
    }
    return load();
  }

  /// 当前已载入的示例梦条数（用于在空状态里提供“查看示例梦”入口）。
  Future<int> count() async {
    final all = await dreams.list(includeSample: true);
    return all.where((d) => d.isSample).length;
  }

  Future<int> load() async {
    final existing = await dreams.list(includeSample: true);
    if (existing.any((d) => d.isSample)) return 0;
    final now = DateTime.now();
    var dayOffset = 40;
    for (final seed in _seeds) {
      dayOffset -= 7;
      final recorded = now.subtract(Duration(days: dayOffset, hours: 3));
      final id = await _insertSample(seed, recorded);
      final symbols = seed.symbols
          .map(
            (s) => ProposedSymbol(
              name: s,
              kind: _kindOf(s),
              quote: _quoteFor(seed.text, s),
            ),
          )
          .toList();
      await dreams.confirm(
        id: id,
        proposal: DreamProposal(
          title: seed.title,
          summary: seed.text.substring(0, seed.text.length.clamp(0, 40)),
          mood: seed.mood,
          moodIntensity: seed.intensity,
          symbols: symbols,
          people: seed.text.contains('同学 A')
              ? [ProposedPerson(alias: '同学 A', quote: '楼梯下面站着同学 A，她没有说话。')]
              : const [],
          validated: true,
        ),
      );
    }
    await settings.setBool('samples_loaded', true);
    return _seeds.length;
  }

  Future<int> _insertSample(
    ({
      String title,
      String text,
      String mood,
      int intensity,
      List<String> symbols,
      String? place,
    })
    seed,
    DateTime recorded,
  ) async {
    final id = await dreams.createDraft(
      transcriptRaw: seed.text.replaceAll('\n', ''),
      transcriptClean: seed.text.replaceAll('\n', ''),
      status: DreamStatus.review,
      wakeMode: 'sample',
      isSample: true,
      title: seed.title,
    );
    // 覆写时间与夜晚日期，使示例分布在过去几周
    final db = dreams.db;
    await db.run(
      'UPDATE dreams SET night_date = ?, recorded_at = ? WHERE id = ?',
      [DreamTime.dateKey(recorded), DreamTime.iso(recorded), id],
    );
    return id;
  }

  String _kindOf(String name) {
    const places = {'旧楼', '楼梯', '车站', '站台', '图书馆', '操场', '教室', '窗'};
    const actions = {'跑步', '考试', '风'};
    if (places.contains(name)) return SymbolKind.place.code;
    if (actions.contains(name)) return SymbolKind.action.code;
    if (name.contains('同学')) return SymbolKind.person.code;
    if (name == '猫') return SymbolKind.animal.code;
    return SymbolKind.object.code;
  }

  String? _quoteFor(String text, String symbol) {
    final parts = text
        .split(RegExp(r'[。！？；]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);
    for (final p in parts) {
      if (p.contains(symbol)) return p;
    }
    return null;
  }
}
