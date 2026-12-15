import 'package:dream_archive/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('启动失败时显示错误原因', (tester) async {
    await tester.pumpWidget(const FatalScreen(message: '测试错误'));
    expect(find.text('启动时遇到问题'), findsOneWidget);
    expect(find.text('测试错误'), findsOneWidget);
  });
}
