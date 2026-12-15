import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../ai/redaction.dart';
import '../../core/theme.dart';
import '../sculpture.dart';

/// 只有检测结果进入导出层。标题、文件名不含私人字段。
class DreamPostcard {
  DreamPostcard(this.result, {this.ai = false});
  final bool ai;
  final RedactionResult result;
  String get heading => ai ? '梦境档案员  ·  AI 生成' : '梦境档案员  ·  私人梦笺';
  String get copy => '${result.text}\n\n$heading';
  ShareParams message() => ShareParams(text: copy, subject: '梦境卡片');
  ShareParams picture(Uint8List bytes) => ShareParams(
    files: [XFile.fromData(bytes, mimeType: 'image/png', name: 'dream.png')],
    fileNameOverrides: const ['dream.png'],
    subject: '梦境卡片',
  );

  Future<Uint8List?> render() async {
    if (result.text.trim().isEmpty || result.text.length > 1200) return null;
    TextPainter layout(String s, TextStyle style) => TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 888);
    final title = layout(
      heading,
      const TextStyle(fontSize: 31, letterSpacing: 4, color: DreamColors.gold),
    );
    final body = layout(
      result.text,
      const TextStyle(
        fontSize: 45,
        height: 1.78,
        letterSpacing: 1,
        color: DreamColors.text,
      ),
    );
    final height = (body.height + 604).ceil().clamp(1260, 4200);
    try {
      if (body.height + 600 > height) return null;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final bounds = Rect.fromLTWH(0, 0, 1080, height.toDouble());
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF273B65), Color(0xFF101C36), DreamColors.night],
          ).createShader(bounds),
      );
      final paint = Paint()..color = const Color(0xB0FFE5B2);
      for (int i = 0; i < 36; i++) {
        canvas.drawCircle(
          Offset(((i * 157) % 980) + 50.0, ((i * i * 43) % 312) + 34.0),
          i % 4 == 0 ? 3 : 1.5,
          paint,
        );
      }
      canvas.save();
      canvas.translate(360, 28);
      await paintCoverModel(canvas, const Size.square(360));
      canvas.restore();
      body.paint(canvas, Offset(96, 398 + (height - body.height - 604) / 2));
      canvas.drawLine(
        Offset(96, height - 158),
        Offset(984, height - 158),
        paint..strokeWidth = 1.3,
      );
      title.paint(canvas, Offset(96, height - 113));
      final picture = recorder.endRecording();
      try {
        final image = await picture.toImage(1080, height);
        try {
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          return png?.buffer.asUint8List();
        } finally {
          image.dispose();
        }
      } finally {
        picture.dispose();
      }
    } finally {
      title.dispose();
      body.dispose();
    }
  }
}
