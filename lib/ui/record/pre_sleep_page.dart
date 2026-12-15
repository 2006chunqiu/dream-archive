import '../sculpture.dart';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/theme.dart';
import '../../core/time.dart';
import '../../services/app_scope.dart';
import '../widgets.dart';

/// S09 睡前打点（F1.6）
///
/// 日期、一句话及咖啡、运动、压力等可选项可增改删。
/// 字段可空，缺填表示“未记录”；按夜晚日期关联到当天的梦。
class PreSleepPage extends StatefulWidget {
  const PreSleepPage({super.key, this.initialDate});

  /// 默认今天；从梦详情进入时可指定该梦的 night_date。
  final String? initialDate;

  @override
  State<PreSleepPage> createState() => _PreSleepPageState();
}

class _PreSleepPageState extends State<PreSleepPage> {
  late final AppScope slf = AppScope.of(context);

  late String _date;
  final _residue = TextEditingController();
  final _goal = TextEditingController();
  String? _caffeine;
  String? _exercise;
  int? _stress;
  int? _sleepQuality;
  bool _loading = true;
  bool _saving = false;
  List<PreSleepLog> _recent = const [];

  final TextEditingController _highlight = TextEditingController();
  final TextEditingController _detail = TextEditingController();
  String? _highlightEmotionValue;
  int? _highlightIntensity;
  bool _showDetail = false;

  static const _highlightEmotions = ['平静', '紧张', '开心', '烦躁', '疲惫', '兴奋'];

  static const _caffeineOptions = ['无', '1 杯', '2 杯', '3 杯以上'];
  static const _exerciseOptions = ['无', '轻度', '中等', '较强'];

  @override
  void initState() {
    super.initState();
    _date = widget.initialDate ?? DreamTime.todayKey();
    _load();
  }

  @override
  void dispose() {
    _residue.dispose();
    _goal.dispose();
    _highlight.dispose();
    _detail.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final log = await slf.misc.preSleep(_date);
    final recent = await slf.misc.recentPreSleep(limit: 14);
    if (!mounted) return;
    setState(() {
      _highlight.text = log?.highlight ?? log?.dayResidue ?? '';
      _detail.text = log?.highlightDetail ?? '';
      _highlightEmotionValue = log?.highlightEmotion;
      _highlightIntensity = log?.highlightIntensity;
      _showDetail = (log?.highlightDetail ?? '').trim().isNotEmpty;
      _residue.text = log?.highlight ?? log?.dayResidue ?? '';
      _goal.text = log?.incubationGoal ?? '';
      _caffeine = log?.caffeine;
      _exercise = log?.exercise;
      _stress = log?.stress;
      _sleepQuality = log?.morningSleepQuality;
      _recent = recent;
      _loading = false;
    });
  }

  Future<void> _pickDate() async {
    final current = DateTime.tryParse(_date) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now(),
      locale: const Locale('zh', 'CN'),
    );
    if (picked == null) return;
    setState(() {
      _date = DreamTime.dateKey(picked);
      _loading = true;
    });
    await _load();
  }

  Future<void> _save() async {
    final highlight = _highlight.text.trim();
    // 快速版允许完全跳过：此时只保存睡眠背景等选项。
    setState(() => _saving = true);
    await slf.misc.upsertPreSleep(
      PreSleepLog(
        id: 0,
        logDate: _date,
        // day_residue 为 v0.2 旧字段，继续与 highlight 保持一致，便于旧读法回退。
        dayResidue: highlight.isEmpty ? null : highlight,
        caffeine: _caffeine,
        exercise: _exercise,
        stress: _stress,
        incubationGoal: _goal.text.trim().isEmpty ? null : _goal.text.trim(),
        morningSleepQuality: _sleepQuality,
        highlight: highlight.isEmpty ? null : highlight,
        highlightEmotion: _highlightEmotionValue,
        highlightIntensity: _highlightIntensity,
        highlightDetail: _detail.text.trim().isEmpty
            ? null
            : _detail.text.trim(),
      ),
    );
    final recent = await slf.misc.recentPreSleep(limit: 14);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _recent = recent;
    });
    Crumbs.show(context, '已保存 ${DreamTime.dateFromKey(_date)} 的打点');
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: '删除这条打点？',
      body: '只删除睡前记录，梦本身不受影响。',
      confirmLabel: '删除',
      danger: true,
    );
    if (!ok) return;
    await slf.misc.deletePreSleep(_date);
    if (!mounted) return;
    setState(() {
      _residue.clear();
      _goal.clear();
      _caffeine = null;
      _exercise = null;
      _stress = null;
      _sleepQuality = null;
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: StudioBar(Relic.sail, title: const Text('睡前打点')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                InkWell(
                  onTap: _pickDate,
                  borderRadius: BorderRadius.circular(DreamSpace.cardRadius),
                  child: DCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.event_outlined,
                          size: 20,
                          color: DreamColors.moon,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '夜晚日期',
                                style: DreamType.small.copyWith(fontSize: 12),
                              ),
                              Text(
                                '${DreamTime.dateFromKey(_date)} · ${DreamTime.weekday(DateTime.parse(_date))}',
                                style: DreamType.body.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '更改',
                          style: DreamType.small.copyWith(
                            color: DreamColors.moon,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '打点按夜晚日期关联到当天的梦，睡前缺填的字段会显示为“未记录”。',
                  style: DreamType.small.copyWith(fontSize: 12),
                ),
                const SizedBox(height: 16),
                // ---- U03 30 秒快速版 ----
                SectionTitle('今天印象最深的一件事'),
                Text(
                  '写一句就够。醒来后看梦境详情时，这段会显示为「昨晚的背景」，'
                  '帮你回想当天发生了什么、和梦有没有关联。',
                  style: DreamType.small.copyWith(fontSize: 12),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _highlight,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 200,
                  style: DreamType.body,
                  decoration: const InputDecoration(
                    hintText: '例如：临时换了汇报场地，一直在陌生楼里找教室',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 10),
                Text('当时的情绪（可选）', style: DreamType.small),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final e in _highlightEmotions)
                      ChoiceChip(
                        label: Text(e),
                        selected: _highlightEmotionValue == e,
                        onSelected: (v) => setState(
                          () => _highlightEmotionValue = v ? e : null,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('强度（1 轻 — 5 强，可选）', style: DreamType.small),
                const SizedBox(height: 6),
                _ScaleRow(
                  value: _highlightIntensity,
                  onChanged: (v) => setState(
                    () => _highlightIntensity = _highlightIntensity == v
                        ? null
                        : v,
                  ),
                ),
                const SizedBox(height: 16),
                // ---- U03 可选补充 ----
                if (!_showDetail)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _showDetail = true),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('补充当时的感受或经过（可选）'),
                    ),
                  )
                else ...[
                  SectionTitle('补充（可选）'),
                  TextField(
                    controller: _detail,
                    minLines: 3,
                    maxLines: 6,
                    style: DreamType.body,
                    decoration: const InputDecoration(
                      hintText: '当时怎么想的、发生了什么、后来怎么样了',
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 8),
                SectionTitle('睡眠背景（可选）'),
                TextField(
                  controller: _goal,
                  style: DreamType.body,
                  decoration: const InputDecoration(
                    hintText: '睡前想梦见的，例如：想看一次海',
                  ),
                ),
                const SizedBox(height: 16),
                SectionTitle('咖啡'),
                _OptionRow(
                  options: _caffeineOptions,
                  value: _caffeine,
                  onChanged: (v) =>
                      setState(() => _caffeine = _caffeine == v ? null : v),
                ),
                const SizedBox(height: 16),
                SectionTitle('运动'),
                _OptionRow(
                  options: _exerciseOptions,
                  value: _exercise,
                  onChanged: (v) =>
                      setState(() => _exercise = _exercise == v ? null : v),
                ),
                const SizedBox(height: 16),
                SectionTitle('压力（1 低 — 5 高）'),
                _ScaleRow(
                  value: _stress,
                  onChanged: (v) =>
                      setState(() => _stress = _stress == v ? null : v),
                ),
                const SizedBox(height: 16),
                SectionTitle('昨夜睡眠质量（1 差 — 5 好）'),
                _ScaleRow(
                  value: _sleepQuality,
                  onChanged: (v) => setState(
                    () => _sleepQuality = _sleepQuality == v ? null : v,
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 52,
                        child: FilledButton(
                          onPressed: _saving ? null : _save,
                          child: const Text('保存这条打点'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 52,
                      width: 52,
                      child: OutlinedButton(
                        onPressed: _delete,
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.zero,
                        ),
                        child: const Icon(Icons.delete_outline, size: 20),
                      ),
                    ),
                  ],
                ),
                if (_recent.isNotEmpty) ...[
                  const SizedBox(height: 28),
                  SectionTitle('最近的打点'),
                  for (final log in _recent) ...[
                    DCard(
                      onTap: () async {
                        setState(() {
                          _date = log.logDate;
                          _loading = true;
                        });
                        await _load();
                      },
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 64,
                            child: Text(
                              DreamTime.dateFromKey(log.logDate),
                              style: DreamType.small.copyWith(
                                color: DreamColors.text,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              log.hasHighlight ? log.highlight! : '（只记录了选项）',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DreamType.small,
                            ),
                          ),
                          if (log.stress != null)
                            DPill(
                              '压力 ${log.stress}/5',
                              dense: true,
                              color: DreamColors.warning,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                ],
              ],
            ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<String> options;
  final String? value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final o in options)
          ChoiceChip(
            label: Text(o),
            selected: value == o,
            onSelected: (_) => onChanged(o),
          ),
      ],
    );
  }
}

class _ScaleRow extends StatelessWidget {
  const _ScaleRow({required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 1; i <= 5; i++)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Semantics(
              button: true,
              label: '$i 分',
              child: GestureDetector(
                onTap: () => onChanged(i),
                child: Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: value == i ? DreamColors.dream : DreamColors.raised,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$i',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: value == i
                          ? const Color(0xFF0B0D1E)
                          : DreamColors.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
