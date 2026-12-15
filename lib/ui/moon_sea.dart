import 'sculpture.dart';

import 'package:flutter/material.dart';

import '../core/theme.dart';

class MoonSea extends StatelessWidget {
  const MoonSea({super.key, this.height, this.relic = Relic.sail});
  final double? height;
  final Relic relic;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: height,
    child: Sculpture(relic, stage: DreamStage.hero),
  );
}

class MoonHeader extends StatelessWidget {
  const MoonHeader({
    super.key,
    required this.date,
    required this.record,
    required this.write,
    required this.onNight,
  });
  final String date;
  final VoidCallback? record, write;
  final VoidCallback onNight;
  @override
  Widget build(BuildContext context) {
    final h = (MediaQuery.sizeOf(context).width * .95).clamp(310.0, 460.0);
    return Stack(
      children: [
        MoonSea(height: h),
        Positioned(
          left: 0,
          top: 0,
          right: 0,
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 20, 0, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  date,
                  style: DreamType.small.copyWith(
                    color: DreamColors.gold,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '记梦',
                  style: DreamType.pageTitle.copyWith(
                    fontSize: 34,
                    letterSpacing: 4,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(18, h * .805, 18, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '还记得什么？',
                style: DreamType.pageTitle.copyWith(
                  fontWeight: FontWeight.w500,
                  letterSpacing: 1,
                  shadows: const [Shadow(blurRadius: 12, color: Colors.black)],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: record,
                style: FilledButton.styleFrom(
                  backgroundColor: DreamColors.gold,
                  foregroundColor: DreamColors.night,
                  minimumSize: const Size(double.infinity, 60),
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.mic_rounded, size: 26),
                label: const Text(
                  '开始录梦',
                  style: TextStyle(
                    letterSpacing: 2,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: write,
                      icon: const Icon(Icons.edit_note_rounded),
                      label: const Text('手写梦境'),
                    ),
                  ),
                  const SizedBox(
                    height: 22,
                    child: VerticalDivider(color: DreamColors.hairline),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: onNight,
                      icon: const Icon(Icons.bedtime_outlined, size: 20),
                      label: const Text('睡前打点'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
