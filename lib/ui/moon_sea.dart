import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'sculpture.dart';

class MoonSea extends StatelessWidget {
  const MoonSea({super.key, this.height, this.relic = Relic.sail});
  final double? height;
  final Relic relic;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Center(
      child: AspectRatio(
        aspectRatio: 1.5,
        child: Sculpture(relic, stage: DreamStage.hero),
      ),
    ),
  );
}

class MoonHeader extends StatelessWidget {
  const MoonHeader({
    super.key,
    required this.date,
    required this.record,
    required this.write,
    required this.onNight,
    required this.mode,
  });
  final String date;
  final VoidCallback? record, write;
  final VoidCallback onNight;
  final Widget mode;
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.height < 670;
    final hour = DateTime.now().hour;
    final title = hour >= 19 || hour < 4 ? '今晚，想记点什么？' : '昨夜梦见了什么？';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(23, compact ? 1 : 10, 14, 0),
          child: Row(
            children: [
              const Icon(
                Icons.wb_twilight_rounded,
                size: 22,
                color: DreamColors.dream,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  date,
                  style: DreamType.label.copyWith(
                    letterSpacing: .4,
                    fontSize: 13,
                  ),
                ),
              ),
              Flexible(
                fit: FlexFit.loose,
                child: Align(alignment: Alignment.centerRight, child: mode),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 3, 20, 4),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              title,
              style: DreamType.pageTitle.copyWith(
                fontSize: 30,
                letterSpacing: 1.0,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        MoonSea(height: (size.width / 1.5).clamp(180.0, 360.0)),
        SizedBox(height: compact ? 5 : 15),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 26),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(40),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x2AC2481D),
                  blurRadius: 18,
                  offset: Offset(0, 7),
                ),
              ],
            ),
            child: FilledButton.icon(
              onPressed: record,
              style: FilledButton.styleFrom(
                backgroundColor: DreamColors.dream,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
                minimumSize: Size.fromHeight(compact ? 54 : 60),
              ),
              icon: const Icon(Icons.mic_rounded, size: 25),
              label: const Text(
                '开始录梦',
                style: TextStyle(
                  fontSize: 18,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 9),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              Expanded(
                child: _secondary(Icons.edit_note_rounded, '手写梦境', write),
              ),
              const SizedBox(
                height: 16,
                child: VerticalDivider(color: DreamColors.hairline),
              ),
              Expanded(
                child: _secondary(Icons.bedtime_outlined, '睡前打点', onNight),
              ),
            ],
          ),
        ),
        SizedBox(height: compact ? 8 : 18),
      ],
    );
  }

  Widget _secondary(IconData icon, String label, VoidCallback? tap) =>
      TextButton.icon(
        onPressed: tap,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          foregroundColor: DreamColors.text,
        ),
        icon: Icon(icon, size: 21, color: DreamColors.moon),
        label: Text(
          label,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
      );
}
