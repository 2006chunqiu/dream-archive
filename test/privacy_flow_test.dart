import 'dart:convert';

import 'package:dream_archive/ui/me/me_page.dart';

import 'dart:io';

import 'package:dream_archive/core/models.dart';
import 'package:dream_archive/platform/storage.dart';
import 'package:dream_archive/services/app_scope.dart';
import 'package:dream_archive/ui/create/share_confirm.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('导出保留中文、换行和非 BMP 字符，排除示例、密钥、真实文件名和内部日志', () async {
    final root = await Directory.systemTemp.createTemp('export_');
    final scope = await AppScope.boot(localStorage: await AppStorage.at(root));
    try {
      await scope.settings.set('test_secret', 'do-not-export');
      const text = '星光🌕\n第二行';
      await scope.dreams.createDraft(
        transcriptClean: text,
        audioPath: 'recordings/local.m4a',
      );
      await scope.dreams.createDraft(isSample: true, transcriptClean: '示例');
      final plain = await Exporter(scope).prepare(includeAudio: false);
      final json = plain['texts'] as Map;
      expect(jsonDecode(json['dreams.json']).single['transcript_clean'], text);
      expect(jsonEncode(plain), isNot(contains('do-not-export')));
      expect(jsonEncode(plain), isNot(contains('local.m4a')));
      expect(jsonEncode(plain), isNot(contains('示例')));
      expect(plain['audio'], isEmpty);
      final full = await Exporter(scope).prepare(includeAudio: true);
      expect((full['audio'] as Map).keys.single, 'recordings/dream_1.m4a');
      expect(
        (full['texts'] as Map)['dreams.json'],
        contains('recordings/dream_1.m4a'),
      );
    } finally {
      scope.dispose();
      await scope.kb.close();
      await scope.db.close();
      await root.delete(recursive: true);
    }
  });

  testWidgets('修改文案必须重扫，旧确认失效，文字预览只包含新结果', (t) async {
    late AppScope scope;
    late Directory temp;
    await t.runAsync(() async {
      temp = await Directory.systemTemp.createTemp('privacy_flow_');
      scope = await AppScope.boot(localStorage: await AppStorage.at(temp));
    });
    Future<void> finishScan() async {
      for (int i = 0; i < 30 && find.text('最终分享预览').evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future.delayed(const Duration(milliseconds: 60)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    t.view.physicalSize = const Size(370, 2200);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(
      MaterialApp(
        home: ShareConfirmPage(
          creation: Creation(
            id: 1,
            type: 'card',
            contentText: '一片星空',
            createdAt: '2026-12-14',
          ),
        ),
      ),
    );
    await finishScan();
    final share = find.widgetWithText(FilledButton, '确认并打开系统分享');
    expect(t.widget<FilledButton>(share).enabled, isFalse);
    await t.tap(find.text('我已核对最终预览'));
    await t.pump();
    expect(t.widget<FilledButton>(share).enabled, isTrue);
    await t.enterText(find.byType(TextField), '一片星空 13812345678');
    await t.pump();
    expect(t.widget<FilledButton>(share).enabled, isFalse);
    await t.tap(find.text('重新检测'));
    await t.pump();
    await finishScan();
    expect(find.textContaining('联络信息 → 13812345678'), findsOneWidget);
    expect(t.widget<FilledButton>(share).enabled, isFalse);
    await t.tap(find.text('文字'));
    await t.pump();
    expect(find.textContaining('一片星空 某电话'), findsOneWidget);
    await t.tap(find.textContaining('联络信息 → 13812345678'));
    await t.pump();
    expect(t.widget<FilledButton>(share).enabled, isFalse);
    await t.tap(find.text('我已核对最终预览'));
    await t.pump();
    expect(t.widget<FilledButton>(share).enabled, isTrue);
    await t.pumpWidget(const SizedBox.shrink());
    await t.runAsync(() async {
      scope.dispose();
      await scope.db.close();
      await scope.kb.close();
      await temp.delete(recursive: true);
    });
  });
}
