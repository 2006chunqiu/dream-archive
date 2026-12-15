import 'package:dream_archive/core/models.dart';
import 'package:dream_archive/data/lin_yu.dart';
import 'package:dream_archive/services/app_scope.dart';
import 'package:dream_archive/ui/read/profile_page.dart';
import 'package:dream_archive/ui/library/dream_detail.dart';
import 'package:dream_archive/ui/sculpture.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart:io';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('演示整理经过正常校验，保留真实输入且不需要用户密钥', () async {
    final demo = await AppScope.boot(demo: true);
    addTearDown(demo.closeDemo);
    const text = '我坐在海边，看见灯塔。';
    final id = await demo.dreams.createDraft(
      status: DreamStatus.review,
      transcriptClean: text,
    );
    await demo.settings.grant('text');
    final result = await demo.jobs.advance(id, overrideText: text);
    expect(result.ok, true, reason: result.message);
    expect((await demo.dreams.byId(id))?.text, text);
    expect(await demo.jobs.apiKey(), isNull);
  });
  testWidgets('画像进入首个原梦后可返回并更改区间，模拟音频与原梦对应', (t) async {
    t.view.physicalSize = const Size(414, 896);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    late AppScope demo;
    await t.runAsync(() async {
      demo = await AppScope.boot(demo: true);
      await LinYu.populate(dreams: demo.dreams, now: DateTime.now());
      await demo.installDemoAudio();
      for (int i = 1; i <= 3; i++) {
        final dream = (await demo.dreams.byId(i))!;
        expect(
          await File(demo.storage.absolute(dream.audioPath!)).length(),
          greaterThan(16000),
        );
      }
      await DreamMaterial.load();
    });
    await t.pumpWidget(
      ArchiveHost(
        scope: demo,
        toggle: () async {},
        child: MaterialApp(
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const ProfilePage(),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('林屿的梦境星图'), findsOneWidget);
    await t.tap(find.text('查看依据'));
    await t.pumpAndSettle();
    await t.tap(find.text('海上图书馆').hitTestable().first);
    await t.pumpAndSettle();
    expect(find.byType(DreamDetailPage), findsOneWidget);
    expect(find.text('回听合成朗读'), findsOneWidget);
    t.state<NavigatorState>(find.byType(Navigator)).pop();
    await t.pumpAndSettle();
    await t.tap(find.text('全部'));
    await t.pumpAndSettle();
    expect(find.textContaining('48 场梦'), findsWidgets);
    await t.pumpWidget(const SizedBox.shrink());
    await t.runAsync(() => demo.closeDemo());
  });
}
