import 'package:dream_archive/ui/record/recovery.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final row in [
    ('E05', true, '回听', 'play'),
    ('E05', true, '重录', 'record'),
    ('E04', true, '取消', 'cancel'),
    ('E11', true, '重试转写', 'asr'),
    ('E11', false, '重新整理', 'text'),
    ('E11', true, '取消', 'cancel'),
    ('E429', true, '手动补写', 'write'),
    ('E10', true, '查看设置', 'settings'),
    ('E413', true, '查看设置', 'settings'),
  ]) {
    testWidgets('recovery ${row.$1} ${row.$3}', (t) async {
      final actions = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RecoveryNotice(
              code: row.$1,
              audio: row.$2,
              retryAudio: () => actions.add('asr'),
              retryText: () => actions.add('text'),
              replay: () => actions.add('play'),
              recordAgain: () => actions.add('record'),
              settings: () => actions.add('settings'),
              cancel: () => actions.add('cancel'),
              write: () => actions.add('write'),
            ),
          ),
        ),
      );
      await t.tap(find.text(row.$3));
      await t.pump();
      expect(actions, [row.$4]);
    });
  }
}
