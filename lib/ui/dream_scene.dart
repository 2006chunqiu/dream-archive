part of 'sculpture.dart';

class _Studio extends CustomPainter {
  _Studio(
    this.relic,
    this.stage,
    this.spin,
    this.pitch,
    this.clock,
    this.zoom,
    this.brushes,
  ) : super(repaint: clock);
  final Relic relic;
  final DreamStage stage;
  final double spin, pitch, zoom;
  final Animation<double> clock;
  final _Brushes? brushes;
  double get time => 2 * m.pi * clock.value;
  static final _motes = List.generate(56, (i) {
    final rng = m.Random(72831 + i * 37);
    return (rng.nextDouble(), rng.nextDouble(), rng.nextDouble());
  });

  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) {
      return;
    }
    final w = size.width, h = size.height, short = size.shortestSide;
    final t = time;
    final icon = stage == DreamStage.icon, strip = stage == DreamStage.strip;
    final viewer = stage == DreamStage.viewer;
    final x = strip
        ? 0.768
        : viewer
        ? 0.50
        : icon
        ? 0.5
        : .55;
    final diameter = icon
        ? short
        : strip
        ? m.min(h * .92, w * .448)
        : viewer
        ? m.min(w * .96, h * .57)
        : short * .616;
    final d = diameter * zoom * (1 + .018 * m.sin(t * 2));
    final center = Offset(
      w * x + .012 * diameter * m.sin(t),
      h *
              (icon
                  ? 0.5
                  : strip
                  ? 0.481
                  : viewer
                  ? 0.408
                  : .394) +
          .019 * diameter * m.sin(t * 2),
    );
    if (!icon) {
      _landscape(c, size, x);
      _mist(c, center, d * .70, const Color(0x80FFF6EB));
      if (viewer && h > w * 1.18) {
        final words = brushes?.memory(relic);
        if (words != null) {
          c.save();
          c.translate(
            w * (.48 + .07 * m.sin(t)),
            h * (.16 + .015 * m.cos(2 * t)),
          );
          c.rotate(-.04 + .028 * m.sin(t));
          c.scale(m.min(w / 375, 1.4));
          words.paint(c, Offset(-words.width / 2, -words.height / 2));
          c.restore();
        }
      }
      _skyObjects(c, size, center, diameter);
      _silk(c, center, diameter, front: false);
    }
    final glass = brushes?.glass;
    if (glass != null) {
      glass
        ..setFloat(0, d)
        ..setFloat(1, d)
        ..setFloat(2, t)
        ..setFloat(3, spin)
        ..setFloat(4, pitch)
        ..setFloat(5, relic.index.toDouble());
      final ink = Paint()..shader = glass;
      void draw(Offset anchor, double reflection) {
        c.save();
        c.translate(anchor.dx, anchor.dy);
        if (reflection > 0) {
          c.scale(1, -reflection);
          c.skew(.046 * m.sin(3 * t), 0);
        }
        c.translate(-d / 2, -d / 2);
        c.drawRect(Rect.fromLTWH(0, 0, d, d), ink);
        c.restore();
      }

      if (!icon && !strip && zoom < 1.25) {
        final surface = h * .628;
        final base = Offset(center.dx, surface + (surface - center.dy) * .38);
        final region = Rect.fromLTRB(
          center.dx - d * .55,
          surface + .5,
          center.dx + d * .55,
          m.min(h, base.dy + .3 * d),
        );
        if (!region.isEmpty) {
          c.save();
          c.clipRect(region);
          c.saveLayer(
            region,
            Paint()
              ..color = Colors.white.withValues(
                alpha: .39 * ((1.25 - zoom) / .25).clamp(0, 1),
              )
              ..imageFilter = ui.ImageFilter.blur(sigmaX: 2.15, sigmaY: 1.67),
          );
          draw(base, .38);
          c.restore();
          c.restore();
        }
      }
      draw(center, 0);
    } else {
      _fallback(c, center, d);
    }
    if (!icon) {
      _silk(c, center, diameter, front: true);
      _dust(c, size);
      _shade(c, size);
    }
  }

  void _landscape(Canvas c, Size size, double focus) {
    final horizon = brushes?.horizon;
    final rect = Offset.zero & size;
    if (horizon != null) {
      horizon
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, time)
        ..setFloat(3, relic.index.toDouble())
        ..setFloat(4, focus)
        ..setFloat(5, spin);
      c.drawRect(rect, Paint()..shader = horizon);
    } else if (brushes != null) {
      paintImage(
        canvas: c,
        rect: rect,
        image: brushes!.art.sky,
        fit: BoxFit.cover,
      );
    } else {
      c.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF626E9E), Color(0xFFF1DCE5), Color(0xFF8F9BC7)],
          ).createShader(rect),
      );
    }
  }

  void _mist(Canvas c, Offset p, double r, Color color) {
    c.drawCircle(
      p,
      r,
      Paint()
        ..shader = RadialGradient(colors: [color, color.withAlpha(0)])
            .createShader(Rect.fromCircle(center: p, radius: r)),
    );
  }

  // Keep each silhouette recognisable on a renderer without runtime shaders.
  void _fallback(Canvas c, Offset p, double d) {
    c.save();
    c.translate(p.dx, p.dy);
    c.scale(d, d);
    c.rotate(.17 * m.sin(spin + time));
    c.scale(.90 + .10 * m.cos(spin), .89 + .11 * m.cos(pitch));
    final pen = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFFFF4E7),
          Color(0xFFABCDED),
          Color(0xFF717AA9),
          Color(0xFFF6CCDB),
        ],
      ).createShader(const Rect.fromLTRB(-.32, -.32, .32, .32));
    switch (relic) {
      case Relic.sail:
        c.rotate(.52);
        c.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(-.25, -.27, .25, -.13),
            const Radius.circular(.03),
          ),
          pen,
        );
        c.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(-.25, -.11, .25, .24),
            const Radius.circular(.03),
          ),
          pen,
        );
      case Relic.books:
        c.rotate(-.24);
        for (int i = -1; i <= 1; i++) {
          c.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset(.02 * i, .16 * i),
                width: .56,
                height: .12,
              ),
              const Radius.circular(.03),
            ),
            pen,
          );
        }
      case Relic.orbit:
        _pearl(c, Offset.zero, .223);
        c.rotate(-.52);
        c.drawOval(
          const Rect.fromLTRB(-.41, -.12, .41, .12),
          pen
            ..strokeWidth = .019
            ..style = PaintingStyle.stroke,
        );
      case Relic.prism:
        c.translate(0, .19);
        c.rotate(-1.32);
        for (int i = 0; i < 7; i++) {
          c.drawOval(const Rect.fromLTRB(-.074, -.51, .074, 0), pen);
          c.rotate(.44);
        }
      case Relic.lamp:
        c.drawPath(
          Path.combine(
            PathOperation.difference,
            Path()..addOval(const Rect.fromLTRB(-.35, -.34, .33, .34)),
            Path()..addOval(const Rect.fromLTRB(-.18, -.47, .45, .13)),
          ),
          pen,
        );
        _pearl(c, const Offset(.13, -.10), .095);
    }
    c.restore();
  }

  void _pearl(Canvas c, Offset p, double r) {
    final rect = Rect.fromCircle(center: p, radius: r);
    c.drawCircle(
      p,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.44, -.6),
          radius: .83,
          colors: [
            Color(0xFFFFFDF2),
            Color(0xFFDFD8FB),
            Color(0xFF7B91C2),
            Color(0xFFFDE5E5),
          ],
        ).createShader(rect),
    );
    c.drawCircle(
      p,
      r,
      Paint()
        ..color = const Color(0xDCFFEFE6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * .024,
    );
  }

  void _skyObjects(Canvas c, Size size, Offset center, double d) {
    final t = time;
    // Three depth planes. Nearer fragments travel further as the camera orbits.
    for (int i = 0; i < 9; i++) {
      final a = i * 2.39 + .19 * m.sin(t + i);
      final z = m.sin(2.1 * i + t), k = 1 / (1.55 - z * .43);
      final p =
          center +
          Offset(
            (.6 + .11 * (i % 3)) * d * m.cos(a) + d * .045 * k * m.sin(t),
            d * (.5 * m.sin(a) + .06 * m.cos(t * 2 + i)),
          );
      final radius = d * k * (i % 3 == 0 ? 0.041 : .024);
      if (i % 2 == 0) {
        final rect = Rect.fromCircle(center: p, radius: radius);
        c.drawCircle(
          p,
          radius,
          Paint()
            ..shader = const RadialGradient(
              center: Alignment(-.15, -.18),
              radius: .62,
              colors: [
                Color(0x04FFFFFF),
                Color(0x0FFFFFFF),
                Color(0x477089B9),
                Color(0xADFFF8EB),
              ],
              stops: [.0, .56, .86, 1],
            ).createShader(rect),
        );
        c.drawArc(
          rect,
          3.62,
          .95,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = radius * .14
            ..color = const Color(0xEFFFFFFF),
        );
      } else {
        c.save();
        c.translate(p.dx, p.dy);
        c.rotate(a + t * (i.isOdd ? 1 : -1));
        c.scale(.5 + .32 * m.cos(t + i), 1);
        final rect = Rect.fromCenter(
          center: Offset.zero,
          width: radius * 2.4,
          height: radius * 1.35,
        );
        c.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(radius * .2)),
          Paint()
            ..shader = const LinearGradient(
              colors: [Color(0xAAE1D5F7), Color(0xEAFFFDF2), Color(0x899EB7D2)],
            ).createShader(rect),
        );
        c.restore();
      }
    }
    if (stage == DreamStage.strip) {
      return;
    }
    for (int i = 0; i < 2; i++) {
      final side = i == 0 ? -1.0 : 1.0;
      final p =
          center +
          Offset(
            side *
                d *
                ((stage == DreamStage.viewer ? .43 : .67) +
                    .045 * m.sin(t + i)),
            d * ((i == 0 ? -.28 : .25) + .06 * m.sin(t * 2 + i)),
          );
      c.save();
      c.translate(p.dx, p.dy);
      c.rotate(-.55 + side * .32 * m.sin(t));
      final k = d * (i == 0 ? 0.00081 : .0011);
      c.scale(k * side, k);
      final plume = Path()
        ..moveTo(-44, 7)
        ..quadraticBezierTo(-19, -35, 46, -12)
        ..quadraticBezierTo(-6, 27, -44, 7);
      c.drawPath(
        plume,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x35D4D0FA), Color(0xECFFF8F2), Color(0x67FFF0E8)],
          ).createShader(plume.getBounds()),
      );
      final pen = Paint()
        ..color = const Color(0xDFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.45;
      c.drawPath(
        Path()
          ..moveTo(-60, 14)
          ..quadraticBezierTo(-8, -5, 46, -12),
        pen,
      );
      pen
        ..strokeWidth = .8
        ..color = const Color(0xAFFFFFFF);
      for (int j = 0; j < 15; j++) {
        final x = -39.0 + j * 4.6, y = 2.0 - x * .2;
        c.drawLine(
          Offset(x, y - 3),
          Offset(x + 11, y - 17 * m.sin((j + 1) / 17 * m.pi) - 3),
          pen,
        );
      }
      c.restore();
    }
  }

  /// A twisted translucent strip projected around the object. Split into
  /// rear and front arcs for occlusion without an off-screen depth buffer.
  void _silk(Canvas c, Offset center, double d, {required bool front}) {
    final t = time, phase = .29 * m.sin(t) + relic.index * .28;
    final top = <Offset>[], bottom = <Offset>[], filament = <Offset>[];
    for (int j = 0; j <= 56; j++) {
      final a = m.pi * (j / 56 + (front ? 0 : 1));
      final z = m.sin(a), k = 1 / (1.29 - z * .25);
      final u = .88 * m.cos(a) * k;
      final v = (.205 * z - .28 * u + .065 * m.cos(3 * a + t * 2 + phase)) * k;
      final normal = Offset(-.16 + .21 * m.cos(2 * a + t), 1);
      final p = center + Offset(u, v) * d;
      final thickness =
          d * k * (.033 + .011 * m.sin(4 * a + t)) * m.sin(2 * a - t + phase);
      top.add(p + normal * thickness);
      bottom.add(p - normal * thickness);
      filament.add(p + normal * (d * k * .063 * m.sin(a * 3 + t + phase)));
    }
    final rect = Rect.fromCenter(center: center, width: d * 1.37, height: d);
    final veil = Path()..addPolygon([...top, ...bottom.reversed], true);
    c.drawPath(
      veil,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0x08FAFCFF),
            Color(0xAAFFFCF5),
            Color(0x28F5E5FF),
            Color(0x73FFDFE9),
            Color(0x37D2F2FF),
            Color(0x00F4F6FF),
          ],
        ).createShader(rect),
    );
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = m.max(.65, d * .003)
      ..shader = const LinearGradient(
        colors: [
          Color(0x0FFFFFFF),
          Color(0xFFFFFAEF),
          Color(0xFFFBF4FF),
          Color(0x10FFFFFF),
        ],
      ).createShader(rect);
    c.drawPath(Path()..addPolygon(top, false), ink);
    ink.strokeWidth *= .58;
    c.drawPath(Path()..addPolygon(bottom, false), ink);
    c.drawPath(Path()..addPolygon(filament, false), ink);
    final light =
        top[((.5 + .495 * m.sin(t * 2 + (front ? 0 : 3))) * 56).round()];
    _mist(c, light, d * .076, const Color(0xAFFFF9DD));
    c.drawCircle(light, d * .008, Paint()..color = Colors.white);
  }

  void _dust(Canvas c, Size s) {
    final t = time, pen = Paint();
    for (int i = 0; i < _motes.length; i++) {
      final (x, y, z) = _motes[i];
      final lum = .5 + .48 * m.cos(t * (1 + i % 4) + i * .73);
      final p = Offset(
        (x + .035 * z * m.sin(t + i)) * s.width,
        (y * .76 + .04 * m.sin(t * 2 + i)) * s.height,
      );
      final r = s.shortestSide * (.001 + .003 * z) * (.5 + lum);
      pen.color = Color.fromRGBO(255, 252, 240, .26 + .64 * lum);
      if (i % 9 == 0) {
        _mist(c, p, r * 7, const Color(0x77FFFBE6));
        c.drawLine(
          p - Offset(0, r * 3.5),
          p + Offset(0, r * 3.5),
          pen..strokeWidth = .75,
        );
        c.drawLine(p - Offset(r * 2.1, 0), p + Offset(r * 2.1, 0), pen);
      }
      c.drawCircle(p, r, pen);
    }
  }

  void _shade(Canvas c, Size s) {
    final rect = Offset.zero & s;
    final viewer = stage == DreamStage.viewer;
    final gradient = stage == DreamStage.strip
        ? const LinearGradient(
            colors: [Color(0xEE111E3A), Color(0xCD23305A), Color(0x001A254A)],
            stops: [0, .34, .71],
          )
        : LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [
              Color(0xC60C1630),
              Color(0x001A254A),
              Color(0x000A1121),
              Color(0xBA0A1121),
              DreamColors.night,
            ],
            stops: viewer
                ? const [0, .20, .625, .791, .98]
                : const [0, .305, .614, .839, 1],
          );
    c.drawRect(rect, Paint()..shader = gradient.createShader(rect));
    if (stage == DreamStage.hero) {
      c.drawRect(
        rect,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-.88, -.76),
            radius: .39,
            colors: [Color(0x640A1121), Color(0x000A1121)],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_Studio old) =>
      old.relic != relic ||
      old.stage != stage ||
      old.spin != spin ||
      old.pitch != pitch ||
      old.zoom != zoom ||
      old.brushes != brushes ||
      old.clock != clock;
}
