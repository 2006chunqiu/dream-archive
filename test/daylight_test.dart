import 'package:dream_archive/core/theme.dart';
import 'package:dream_archive/ui/moon_sea.dart';
import 'package:dream_archive/ui/sculpture.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('晴昼正文、辅助文字和实色按钮对比度', () {
    double contrast(Color light, Color dark) =>
        (light.computeLuminance() + .05) / (dark.computeLuminance() + .05);
    expect(DreamTheme.build().brightness, Brightness.light);
    for (final c in [
      DreamColors.text,
      DreamColors.textDim,
      DreamColors.dream,
      DreamColors.moon,
      DreamColors.gold,
      DreamColors.error,
    ]) {
      expect(
        contrast(DreamColors.night, c),
        greaterThanOrEqualTo(4.5),
        reason: c.toString(),
      );
    }
    for (final c in [DreamColors.dream, DreamColors.moon]) {
      expect(contrast(Colors.white, c), greaterThanOrEqualTo(4.5));
    }
  });
  testWidgets('窄屏放大文字且关闭动画时，首屏能够直接录梦、手写和打点', (t) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final clicks = <int>[];
    await t.pumpWidget(
      MaterialApp(
        theme: DreamTheme.build(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 568),
            textScaler: TextScaler.linear(1.3),
            disableAnimations: true,
          ),
          child: Scaffold(
            body: ListView(
              children: [
                MoonHeader(
                  date: '12月20日 · 周日',
                  mode: const Text('免费体验'),
                  record: () => clicks.add(1),
                  write: () => clicks.add(2),
                  onNight: () => clicks.add(3),
                ),
              ],
            ),
            bottomNavigationBar: const SizedBox(height: 66),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    for (final title in ['开始录梦', '手写梦境', '睡前打点']) {
      final button = find.text(title);
      expect(t.getBottomLeft(button).dy, lessThan(502));
      await t.tap(button);
    }
    expect(clicks, [1, 2, 3]);
    expect(t.takeException(), isNull);
  });
  testWidgets('插画仍可打开对应三维意象', (t) async {
    for (final r in Relic.values.skip(1)) {
      await t.pumpWidget(
        MaterialApp(
          theme: DreamTheme.build(),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(body: GalleryTitle('档案', '打开查看', r)),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byType(Sculpture));
      await t.pumpAndSettle();
      expect(find.text(r.title), findsOneWidget);
      await t.tap(find.text('收起'));
      await t.pumpAndSettle();
    }
  });
}
