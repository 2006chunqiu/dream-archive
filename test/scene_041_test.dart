import 'package:dream_archive/ui/sculpture.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('环境纹理和两套材质能加载，五个意象实际成像不同，关闭动效仍可旋转', (t) async {
    final art = await t.runAsync(() => DreamMaterial.load());
    expect(art?.glass, isNotNull);
    expect(art?.horizon, isNotNull);
    final boundary = GlobalKey();
    Future<int> frame() async {
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final hash = await t.runAsync(() async {
        final image = await render.toImage();
        try {
          final bytes = await image.toByteData();
          return Object.hashAll(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
      return hash!;
    }

    final signatures = <int>{};
    for (final model in Relic.values) {
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: boundary,
                  child: SizedBox.square(
                    dimension: 160,
                    child: Sculpture(model, key: ValueKey(model)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final a = await frame();
      signatures.add(a);
      await t.pump(const Duration(seconds: 2));
      expect(await frame(), a, reason: model.title);
      await t.drag(find.byType(Sculpture), const Offset(64, 0));
      await t.pumpAndSettle();
      expect(await frame(), isNot(a), reason: model.title);
    }
    expect(signatures.length, 5);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('窄屏下可以打开并循环浏览全部意象', (t) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: GalleryTitle('读梦', '从一条线索出发', Relic.orbit),
          ),
        ),
      ),
    );
    await t.tap(find.byType(Sculpture));
    await t.pumpAndSettle();
    for (int n = 0; n < 6; n++) {
      expect(find.text(Relic.values[(n + 2) % 5].title), findsOneWidget);
      await t.tap(find.byTooltip('下一个意象'));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('收起'));
    await t.pumpAndSettle();
    expect(find.byType(Sculpture), findsOneWidget);
  });
}
