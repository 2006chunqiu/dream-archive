import 'dart:math' as m;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import 'daylight.dart';

part 'dream_scene.dart';

enum Relic {
  sail('浮光方晶', '醒来时，梦还悬在水面。'),
  books('记忆折页', '有些片段，在另一夜重新相遇。'),
  orbit('潮汐星环', '循着反复出现的意象，回到那场梦。'),
  prism('绽梦之花', '没做完的梦，又长出一种结局。'),
  lamp('月栖', '把今夜的微光，留给明早的自己。');

  const Relic(this.title, this.line);
  final String title, line;
}

enum DreamStage { icon, hero, strip, viewer }

/// 每种程序与环境纹理只加载一次。每个画布单独拥有可变的 uniform。
class DreamMaterial {
  DreamMaterial._(this.sky, this.glass, this.horizon);
  final ui.Image sky;
  final ui.FragmentProgram? glass, horizon;
  static DreamMaterial? _ready;
  static Future<DreamMaterial?>? _future;
  static Future<DreamMaterial?> load() => _future ??= _load();
  static Future<DreamMaterial?> _load() async {
    try {
      final bytes = await rootBundle.load('assets/art/veil.png');
      final codec = await ui.instantiateImageCodec(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      final ui.Image sky;
      try {
        sky = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
      Future<ui.FragmentProgram?> compile(String path) async {
        try {
          return await ui.FragmentProgram.fromAsset(path);
        } catch (e) {
          debugPrint('Dream material unavailable: $e');
          return null;
        }
      }

      return _ready = DreamMaterial._(
        sky,
        await compile('shaders/crystal.frag'),
        await compile('shaders/horizon.frag'),
      );
    } catch (e) {
      debugPrint('Dream panorama unavailable: $e');
      return null;
    }
  }
}

class _Brushes {
  _Brushes(this.art) {
    glass = art.glass?.fragmentShader();
    horizon = art.horizon?.fragmentShader();
    glass?.setImageSampler(0, art.sky);
    horizon?.setImageSampler(0, art.sky);
  }
  final DreamMaterial art;
  late final ui.FragmentShader? glass, horizon;
  TextPainter? _words;
  Relic? _cached;
  TextPainter memory(Relic relic) {
    if (_cached != relic) {
      _words?.dispose();
      _cached = relic;
      _words = TextPainter(
        text: TextSpan(
          text: const ['初 醒', '旧 梦', '回 声', '未 完', '归 途'][relic.index],
          style: const TextStyle(
            color: Color(0x4CFFFFFF),
            letterSpacing: 12,
            fontSize: 18,
            fontWeight: FontWeight.w300,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    }
    return _words!;
  }

  void dispose() {
    _words?.dispose();
    glass?.dispose();
    horizon?.dispose();
  }
}

class Sculpture extends StatefulWidget {
  const Sculpture(
    this.relic, {
    super.key,
    this.size = 54,
    this.stage = DreamStage.icon,
  });
  final Relic relic;
  final double size;
  final DreamStage stage;
  @override
  State<Sculpture> createState() => _SculptureState();
}

class _SculptureState extends State<Sculpture>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 32),
  );
  _Brushes? _brushes;
  double spin = 0, pitch = 0, zoom = 1, _startZoom = 1;
  bool _held = false;
  bool get illustrated =>
      widget.stage == DreamStage.strip || widget.stage == DreamStage.hero;
  bool get large => widget.stage == DreamStage.viewer;
  @override
  void initState() {
    super.initState();
    if (illustrated) return;
    final ready = DreamMaterial._ready;
    if (ready != null) {
      _brushes = _Brushes(ready);
      return;
    }
    DreamMaterial.load().then((v) {
      if (mounted && v != null) {
        setState(() => _brushes = _Brushes(v));
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    if (illustrated ||
        _held ||
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _brushes?.dispose();
    super.dispose();
  }

  void _open() {
    final still = MediaQuery.disableAnimationsOf(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: DreamColors.night,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(disableAnimations: still),
        child: _Exhibition(first: widget.relic),
      ),
    );
  }

  void _release() {
    _held = false;
    _sync();
  }

  @override
  Widget build(BuildContext context) => illustrated
      ? Semantics(
          label: '查看三维意象，${widget.relic.title}',
          button: true,
          child: GestureDetector(
            onTap: _open,
            behavior: HitTestBehavior.opaque,
            child: widget.relic == Relic.sail
                ? const MorningSky()
                : PaperArt(widget.relic.index),
          ),
        )
      : Semantics(
          label: '${widget.relic.title}，三维模型',
          hint: large ? '双击复位' : '点按放大',
          button: !large,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: large ? null : _open,
            onDoubleTap: large
                ? () => setState(() {
                    spin = pitch = 0;
                    zoom = 1;
                    _clock.value = 0;
                    _release();
                  })
                : null,
            onHorizontalDragStart: large
                ? null
                : (_) {
                    _clock.stop();
                    _held = true;
                  },
            onHorizontalDragUpdate: large
                ? null
                : (e) => setState(() {
                    spin +=
                        e.delta.dx * 4 / (context.size?.width ?? widget.size);
                  }),
            onHorizontalDragEnd: large ? null : (_) => _release(),
            onHorizontalDragCancel: large ? null : _release,
            onScaleStart: large
                ? (e) {
                    _clock.stop();
                    _held = true;
                    _startZoom = zoom;
                  }
                : null,
            onScaleUpdate: large
                ? (e) => setState(() {
                    spin += e.focalPointDelta.dx * .014;
                    pitch = (pitch + e.focalPointDelta.dy * .014).clamp(
                      -1.5,
                      1.5,
                    );
                    zoom = (_startZoom * e.scale).clamp(.62, 1.75);
                  })
                : null,
            onScaleEnd: large ? (_) => _release() : null,
            child: RepaintBoundary(
              child: ClipRect(
                // 使用统一的暖色调矩阵，保留玻璃模型原有的反射和交互。
                child: ColorFiltered(
                  colorFilter: const ColorFilter.matrix([
                    .78,
                    .42,
                    -.2,
                    0,
                    1,
                    .12,
                    .77,
                    .11,
                    0,
                    0,
                    -.08,
                    .79,
                    .29,
                    0,
                    -9,
                    0,
                    0,
                    0,
                    1,
                    0,
                  ]),
                  child: CustomPaint(
                    size: Size.square(widget.size),
                    painter: _Studio(
                      widget.relic,
                      widget.stage,
                      spin,
                      pitch,
                      _clock,
                      zoom,
                      _brushes,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
}

class _Exhibition extends StatefulWidget {
  const _Exhibition({required this.first});
  final Relic first;
  @override
  State<_Exhibition> createState() => _ExhibitionState();
}

class _ExhibitionState extends State<_Exhibition> {
  late int index = widget.first.index;
  void _move(int by) =>
      setState(() => index = (index + by) % Relic.values.length);
  @override
  Widget build(BuildContext context) {
    final relic = Relic.values[index];
    final still = MediaQuery.disableAnimationsOf(context);
    return FractionallySizedBox(
      heightFactor: .94,
      child: LayoutBuilder(
        builder: (ctx, box) {
          final tight =
              box.maxHeight < 490 ||
              MediaQuery.textScalerOf(ctx).scale(15) > 24;
          return Stack(
            fit: StackFit.expand,
            children: [
              AnimatedSwitcher(
                duration: still
                    ? Duration.zero
                    : const Duration(milliseconds: 580),
                layoutBuilder: (child, older) =>
                    Stack(fit: StackFit.expand, children: [...older, ?child]),
                child: Sculpture(
                  relic,
                  key: ValueKey(index),
                  stage: DreamStage.viewer,
                ),
              ),
              Positioned(
                top: 10,
                left: 20,
                right: 10,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '梦境意象     0${index + 1}  /  05',
                        style: DreamType.label.copyWith(
                          letterSpacing: 1.4,
                          color: DreamColors.text,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text('收起', style: DreamType.body),
                    ),
                  ],
                ),
              ),
              Positioned(
                bottom: 0,
                left: 10,
                right: 10,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: tight ? 6 : 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            IconButton(
                              tooltip: '上一个意象',
                              onPressed: () => _move(-1),
                              icon: const Icon(Icons.chevron_left_rounded),
                            ),
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  relic.title,
                                  style: DreamType.pageTitle.copyWith(
                                    letterSpacing: 5,
                                    fontSize: 26,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '下一个意象',
                              onPressed: () => _move(1),
                              icon: const Icon(Icons.chevron_right_rounded),
                            ),
                          ],
                        ),
                        if (!tight) ...[
                          const SizedBox(height: 4),
                          Text(
                            relic.line,
                            textAlign: TextAlign.center,
                            style: DreamType.body.copyWith(
                              color: DreamColors.gold,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 22),
                          const Text(
                            '拖动旋转  ·  双指缩放  ·  双击复位',
                            style: DreamType.small,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class GalleryTitle extends StatelessWidget {
  const GalleryTitle(this.title, this.subtitle, this.relic, {super.key});
  final String title, subtitle;
  final Relic relic;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(5, 0, 0, 8),
    child: Row(
      children: [
        Expanded(
          flex: 51,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: DreamType.pageTitle.copyWith(
                  fontSize: 31,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(height: 7),
              Text(subtitle, style: DreamType.small.copyWith(fontSize: 14)),
            ],
          ),
        ),
        Expanded(flex: 49, child: Sculpture(relic, stage: DreamStage.strip)),
      ],
    ),
  );
}

/// 仅绘制固定场景，分享图不截取屏幕、不含个人资料。
Future<void> paintCoverModel(Canvas canvas, Size size) async {
  final art = await DreamMaterial.load();
  final brushes = art == null ? null : _Brushes(art);
  try {
    _Studio(
      Relic.prism,
      DreamStage.icon,
      .0,
      .0,
      const AlwaysStoppedAnimation(0),
      1,
      brushes,
    ).paint(canvas, size);
  } finally {
    brushes?.dispose();
  }
}

class StudioBar extends AppBar {
  StudioBar(
    Relic relic, {
    super.key,
    super.title,
    super.leading,
    super.backgroundColor,
    List<Widget>? actions,
    super.automaticallyImplyLeading,
    super.bottom,
    super.centerTitle,
    super.elevation,
    super.surfaceTintColor,
  }) : super(
         actions: [
           ...?actions,
           Padding(
             padding: const EdgeInsets.only(right: 8),
             child: Sculpture(relic, size: 50),
           ),
         ],
       );
}
