import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/theme.dart';
import '../../data/dream_profile.dart';
import '../sculpture.dart';

Color moodColor(Mood? mood) => switch (mood) {
  Mood.calm => const Color(0xff8edfe1),
  Mood.wonder => const Color(0xffc4b2ff),
  Mood.joy => const Color(0xffffdf9c),
  Mood.longing => const Color(0xffefb9d6),
  Mood.tense => const Color(0xffffb18e),
  Mood.sad => const Color(0xff89aff0),
  Mood.angry => const Color(0xfff88ca2),
  Mood.confused => const Color(0xff8da7de),
  Mood.fear => const Color(0xffb7a2d3),
  null => DreamColors.textDim,
};

/// 星点位置由各梦的日期和意象确定，未使用随机种子或外部服务。
class ProfileStars extends StatefulWidget {
  const ProfileStars(this.data, {super.key});
  final ProfilePeriod data;
  @override
  State<ProfileStars> createState() => _ProfileStarsState();
}

class _ProfileStarsState extends State<ProfileStars>
    with SingleTickerProviderStateMixin {
  late final t = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 42),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      t.stop();
    } else if (!t.isAnimating) {
      t.repeat();
    }
  }

  @override
  void dispose() {
    t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.data;
    final shape = switch (p.moods.firstOrNull?.dreams.first.mood) {
      Mood.calm => Relic.lamp,
      Mood.joy => Relic.prism,
      Mood.wonder => Relic.orbit,
      Mood.longing => Relic.books,
      _ => Relic.sail,
    };
    return Semantics(
      label: '梦境星图，${math.min(90, p.count)} 颗星',
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _Stars(p, t),
          child: Center(child: Sculpture(shape, size: 78)),
        ),
      ),
    );
  }
}

class _Stars extends CustomPainter {
  _Stars(this.p, this.t) : super(repaint: t);
  final ProfilePeriod p;
  final Animation<double> t;
  @override
  bool shouldRepaint(_Stars old) => old.p != p || old.t != t;
  @override
  void paint(Canvas canvas, Size s) {
    final r = s.shortestSide / 2, center = s.center(Offset.zero);
    final area = Rect.fromCircle(center: center, radius: r * 1.13);
    canvas.drawCircle(
      center,
      r * 1.13,
      Paint()
        ..shader = RadialGradient(
          colors: [
            moodColor(p.moods.firstOrNull?.dreams.first.mood).withAlpha(99),
            const Color(0x005369a9),
          ],
        ).createShader(area),
    );
    canvas.save();
    canvas.translate(center.dx, center.dy);
    final phase = t.value * math.pi * 2;
    final arc = Paint()
      ..color = const Color(0x54bdd5ff)
      ..strokeWidth = .65
      ..style = PaintingStyle.stroke;
    for (int orbit = 0; orbit < 3; orbit++) {
      canvas.save();
      canvas.rotate(-.48 + orbit * .50 + .08 * math.sin(phase + orbit));
      final a = r * (.74 + orbit * .115), b = r * (.38 + .12 * orbit);
      canvas.drawOval(Rect.fromLTRB(-a, -b, a, b), arc);
      final stars = p.dreams.take(90);
      for (final d in stars) {
        final seed = '${d.night}/${d.id}/${d.symbols.keys.join()}'.runes
            .fold<int>(0, (v, c) => (v * 31 + c) & 0x7fffffff);
        if (seed % 3 != orbit) continue;
        final u =
            phase * (orbit == 1 ? -1 : 1) +
            math.pi * 2 * ((seed ~/ 3) % 4093) / 4093;
        final k = 1 / (1.12 - .12 * math.sin(u));
        final point = Offset(a * math.cos(u), b * math.sin(u));
        final color = moodColor(d.mood);
        final size = k * (1.1 + (d.intensity ?? 2) * .30);
        canvas.drawCircle(
          point,
          size * 2.15,
          Paint()..color = color.withAlpha(50),
        );
        canvas.drawCircle(point, size, Paint()..color = color);
        if (d.lucid) canvas.drawCircle(point, size * 2.8, arc);
      }
      canvas.restore();
    }
    canvas.restore();
  }
}
