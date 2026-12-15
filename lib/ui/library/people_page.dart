import '../sculpture.dart';

import 'package:flutter/material.dart';

import '../../core/notices.dart';
import '../../core/theme.dart';
import '../../core/time.dart';
import '../../services/app_scope.dart';
import '../common.dart';
import '../widgets.dart';
import 'dream_detail.dart';

/// S16 人物表：代号和出场次数（F2.5）。
/// 展示名只用于本地映射或用户授权处理。
class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key});

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  late final AppScope slf = AppScope.of(context);
  List<
    ({int id, String alias, String? displayName, String? relation, int count})
  >
  _people = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final people = await slf.symbols.people();
    if (!mounted) return;
    setState(() {
      _people = people;
      _loading = false;
    });
  }

  Future<void> _edit(
    ({int id, String alias, String? displayName, String? relation, int count})
    p,
  ) async {
    final display = TextEditingController(text: p.displayName ?? '');
    final relation = TextEditingController(text: p.relation ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('人物：${p.alias}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: display,
              decoration: const InputDecoration(hintText: '本地展示名（仅存本机）'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: relation,
              decoration: const InputDecoration(hintText: '关系，例如：同学、家人'),
            ),
            const SizedBox(height: 12),
            const InlineHint('展示名不会随导出上传给模型；分享前会按人物表做本地替换。'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    final d = display.text.trim();
    final r = relation.text.trim();
    display.dispose();
    relation.dispose();
    if (ok != true) return;
    await slf.symbols.setPersonDisplay(
      p.id,
      d.isEmpty ? null : d,
      r.isEmpty ? null : r,
    );
    _load();
  }

  Future<void> _openDreams(
    ({int id, String alias, String? displayName, String? relation, int count})
    p,
  ) async {
    final dreams = await slf.symbols.dreamsForPerson(p.id);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (ctx, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.all(16),
          children: [
            Text('${p.displayName ?? p.alias} 出场的梦', style: DreamType.section),
            const SizedBox(height: 12),
            if (dreams.isEmpty)
              const Text('还没有入库的梦', style: DreamType.small)
            else
              for (final d in dreams)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: DCard(
                    onTap: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => DreamDetailPage(dreamId: d.id),
                        ),
                      );
                    },
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                d.title ?? '未命名',
                                style: DreamType.body.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                DreamTime.dateFromKey(d.nightDate),
                                style: DreamType.small,
                              ),
                            ],
                          ),
                        ),
                        MoodPill(d.moodEnum),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DPage(
      relic: Relic.books,
      title: '人物表',
      subtitle: '取名只在本机映射；分享前可替换',
      child: _loading
          ? const LoadingBox(height: 240)
          : _people.isEmpty
          ? NoticeView(notice: DreamNotice.e14(0))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final p in _people) ...[
                  DCard(
                    onTap: () => _openDreams(p),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: DreamColors.dream.withValues(
                            alpha: 0.25,
                          ),
                          child: Text(
                            (p.displayName ?? p.alias).characters.first,
                            style: DreamType.body.copyWith(
                              color: DreamColors.text,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.displayName ?? p.alias,
                                style: DreamType.body.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  '代号 ${p.alias}',
                                  if ((p.relation ?? '').isNotEmpty)
                                    p.relation!,
                                  '出场 ${p.count} 次',
                                ].join(' · '),
                                style: DreamType.small,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '编辑展示名',
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          onPressed: () => _edit(p),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 8),
                const InlineHint('人物代号来自梦里的称呼（如“同学 A”），整理时不会推断真实身份。'),
              ],
            ),
    );
  }
}
