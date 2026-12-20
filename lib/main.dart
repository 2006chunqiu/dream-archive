import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'ui/sculpture.dart';

/// 真实运行：初始化平台服务后启动应用。
///
/// 数据目录为应用私有目录（Android: /data/data/<pkg>/files/dream_archive）。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Color(0xFFFCF8EF),
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  debugPrint('[boot] start ${DateTime.now().toIso8601String()}');
  try {
    await bootstrap();
    debugPrint('[boot] ready ${DateTime.now().toIso8601String()}');
  } catch (e, st) {
    debugPrint('[boot] failed: $e\n$st');
    runApp(FatalScreen(message: '$e'));
  }
}

class FatalScreen extends StatelessWidget {
  const FatalScreen({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFFFCF8EF),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Sculpture(Relic.lamp, size: 104),
                const SizedBox(height: 12),
                const Text(
                  '启动时遇到问题',
                  style: TextStyle(
                    color: Color(0xFF163B32),
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF616C64),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
