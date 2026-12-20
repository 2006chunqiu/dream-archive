import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// 一幅横向主画，或四格插画中的一格。每张插画按原始比例展示。
class PaperArt extends StatelessWidget {
  const PaperArt(this.index, {super.key});
  final int index;
  @override
  Widget build(BuildContext context) {
    final hero = index == 0;
    final image = Image.asset(
      hero ? 'assets/art/daybreak.png' : 'assets/art/chapters.png',
      excludeFromSemantics: true,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
      cacheWidth: hero ? 1152 : 1024,
    );
    final part = index - 1;
    return IgnorePointer(
      child: RepaintBoundary(
        child: AspectRatio(
          aspectRatio: 1.5,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (hero)
                image
              else
                ClipRect(
                  child: FractionallySizedBox(
                    widthFactor: 2,
                    heightFactor: 2,
                    alignment: Alignment(
                      part.isEven ? -1 : 1,
                      part < 2 ? -1 : 1,
                    ),
                    child: image,
                  ),
                ),
              if (!hero) const _Feather(horizontal: true),
              const _Feather(horizontal: false),
            ],
          ),
        ),
      ),
    );
  }
}

class _Feather extends StatelessWidget {
  const _Feather({required this.horizontal});
  final bool horizontal;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: horizontal ? Alignment.centerLeft : Alignment.topCenter,
        end: horizontal ? Alignment.centerRight : Alignment.bottomCenter,
        colors: const [
          DreamColors.night,
          Color(0x00FCF8EF),
          Color(0x00FCF8EF),
          DreamColors.night,
        ],
        stops: const [0, .115, .855, 1],
      ),
    ),
  );
}

/// 飘动的花粉绘制在独立图层，静态画面不随动画重绘。
class MorningSky extends StatefulWidget {
  const MorningSky({super.key});
  @override
  State<MorningSky> createState() => _MorningSkyState();
}

class _MorningSkyState extends State<MorningSky>
    with SingleTickerProviderStateMixin {
  late final _time = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 19),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _time.stop();
    } else if (!_time.isAnimating) {
      _time.repeat();
    }
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const PaperArt(0),
      Positioned.fill(
        child: IgnorePointer(
          child: RepaintBoundary(child: CustomPaint(painter: _Pollen(_time))),
        ),
      ),
    ],
  );
}

class _Pollen extends CustomPainter {
  _Pollen(this.time) : super(repaint: time);
  final Animation<double> time;
  @override
  void paint(Canvas c, Size s) {
    final pen = Paint();
    for (int i = 0; i < 20; i++) {
      final t = (time.value + i * .38197) % 1;
      final a = t * math.pi * 2;
      final p = Offset(
        s.width * ((i * .147 + time.value + .025 * math.sin(2 * a)) % 1),
        s.height * (.50 + .29 * math.sin(a) + .09 * math.sin(i * 15.3 + a)),
      );
      final r = (1.1 + .55 * math.cos(i * 7 + a * 3));
      pen.color =
          (i % 4 == 0 ? const Color(0xffe38725) : const Color(0xfffffde5))
              .withValues(alpha: .55 + .32 * math.sin(a * 3));
      c.drawCircle(p, r, pen);
      if (i % 5 == 0) {
        c.drawOval(Rect.fromCenter(center: p, width: 1, height: 6 * r), pen);
        c.drawOval(Rect.fromCenter(center: p, width: 4 * r, height: .8), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_Pollen old) => old.time != time;
}
