import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../sculpture.dart';

/// Each node has a real 3-D position. Rotation and distance drive projection,
/// depth ordering, parallax, reflection, node size and hit targets together.
typedef Satellite = ({String name, int weight, Color tint});

class OrbitMap extends StatefulWidget {
  const OrbitMap({
    super.key,
    required this.nodes,
    required this.onTap,
    required this.relic,
    required this.seed,
  });
  final List<Satellite> nodes;
  final int seed;
  final Relic relic;
  final ValueChanged<int> onTap;
  @override
  State<OrbitMap> createState() => _OrbitState();
}

class _OrbitState extends State<OrbitMap> with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 52),
  );
  double turn = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      clock.stop();
    } else if (!clock.isAnimating) {
      clock.repeat();
    }
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(26),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (e) => setState(() => turn += e.delta.dx * .012),
      child: LayoutBuilder(
        builder: (ctx, c) {
          final w = c.maxWidth, h = math.min(370.0, w * 1.06);
          return SizedBox(
            height: h,
            child: AnimatedBuilder(
              animation: clock,
              child: IgnorePointer(
                child: Sculpture(widget.relic, size: h * .42),
              ),
              builder: (ctx, core) {
                final t = clock.value * math.pi * 2, n = widget.nodes.length;
                final points = <({int i, Offset p, double z})>[];
                final cx = w / 2, cy = h * .48;
                for (int i = 0; i < n; i++) {
                  final a =
                      turn + 2 * math.pi * i / n + t + (widget.seed % 71) / 100;
                  final x = math.cos(a), z = math.sin(a);
                  final y = math.sin(a) * .78 + .07 * math.sin(t * 2 + i * 3);
                  final lens = 3.9 / (4.2 - .49 * z);
                  points.add((
                    i: i,
                    p: Offset(
                      cx + x * w * .379 * lens,
                      cy + y * h * .442 * lens,
                    ),
                    z: z,
                  ));
                }
                points.sort((a, b) => a.z.compareTo(b.z));
                return Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _OrbitPaint(
                          points,
                          widget.nodes,
                          t,
                          widget.seed,
                        ),
                      ),
                    ),
                    Center(child: core),
                    for (final point in points)
                      Positioned(
                        left: point.p.dx - 40,
                        top: point.p.dy - 21,
                        width: 80,
                        height: 63,
                        child: Semantics(
                          button: true,
                          label: widget.nodes[point.i].name,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => widget.onTap(point.i),
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: const Color(0xb00e1531),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  child: Text(
                                    widget.nodes[point.i].name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: DreamType.small.copyWith(
                                      color: const Color(0xfff5f4ff),
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          );
        },
      ),
    ),
  );
}

class _OrbitPaint extends CustomPainter {
  _OrbitPaint(this.points, this.nodes, this.t, this.seed);
  final List<({int i, Offset p, double z})> points;
  final List<Satellite> nodes;
  final int seed;
  final double t;
  @override
  void paint(Canvas c, Size s) {
    final rect = Offset.zero & s, o = s.center(Offset.zero);
    final tint = nodes.firstOrNull?.tint ?? DreamColors.moon;
    c.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: .77,
          center: const Alignment(.03, .22),
          colors: [
            Color.lerp(tint, const Color(0xff465286), .7)!,
            const Color(0xff283458),
            const Color(0xff121a37),
          ],
        ).createShader(rect),
    );
    final rng = math.Random(seed);
    final paint = Paint();
    for (int i = 0; i < 82; i++) {
      final r = Offset(
        rng.nextDouble() * s.width,
        rng.nextDouble() * s.height + math.sin(t + i) * 3,
      );
      c.drawCircle(
        r,
        .45 + rng.nextDouble() * .85,
        paint
          ..color = Colors.white.withValues(
            alpha: .28 + .23 * math.sin(t * 2 + i),
          ),
      );
    }
    for (int i = 0; i < 5; i++) {
      final e = Rect.fromCenter(
        center: o.translate(0, (i - 2) * 2),
        width: s.width * (.61 + i * .039),
        height: s.height * (.62 + i * .012),
      );
      c.drawOval(
        e,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .75
          ..color = const Color(0x29b2cdff),
      );
    }
    for (final v in points) {
      final n = nodes[v.i],
          r = (8 + math.min(8, math.sqrt(n.weight) * 2)) * (1 + .15 * v.z);
      final p = v.p;
      c.drawPath(
        Path()
          ..moveTo(o.dx, o.dy)
          ..quadraticBezierTo(
            (o.dx + p.dx) * .5 + v.z * 15,
            (o.dy + p.dy) * .5 + 15,
            p.dx,
            p.dy,
          ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.min(2, .5 + n.weight * .18)
          ..color = n.tint.withValues(alpha: .38),
      );
      c.drawCircle(
        p,
        r * 2.5,
        Paint()
          ..shader = RadialGradient(
            colors: [
              n.tint.withValues(alpha: .55),
              n.tint.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: p, radius: r * 2.5)),
      );
      c.drawCircle(
        p,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-.37, -.44),
            radius: .82,
            colors: [Colors.white, n.tint, const Color(0x66394575), n.tint],
            stops: const [0, .27, .75, 1],
          ).createShader(Rect.fromCircle(center: p, radius: r)),
      );
      c.drawCircle(
        p,
        r,
        Paint()
          ..color = const Color(0x99f4f6ff)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .8,
      );
    }
  }

  @override
  bool shouldRepaint(_OrbitPaint old) => true;
}
