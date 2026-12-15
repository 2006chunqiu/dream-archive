import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 暮蓝与珍珠白，主操作与辅助操作分色。
class DreamColors {
  DreamColors._();
  static const gold = Color(0xFFFFE1CC);

  static const Color night = Color(0xFF0A1121); // 深夜蓝 背景
  static const Color card = Color(0xFF18233B); // 卡片
  static const Color raised = Color(0xFF253253); // 抬升表面
  static const Color dream = Color(0xFFC1C8FF); // 梦紫 主要操作
  static const Color moon = Color(0xFF99DFE5); // 月光青 来源链接
  static const Color text = Color(0xFFF4F4FA); // 主文字
  static const Color textDim = Color(0xFFACBBD3); // 辅助文字
  static const Color success = Color(0xFF4CC38A);
  static const Color warning = Color(0xFFF2B84B);
  static const Color error = Color(0xFFFF9399);

  static const Color hairline = Color(0x14ACBBD3); // 分隔线（辅助文字 8%）
  static const Color scrim = Color(0xCC0A1121);
}

/// 排版：页面标题 22sp、分区 18sp、正文 16sp、辅助 13sp，梦正文行高 1.7。
class DreamType {
  DreamType._();

  static const TextStyle pageTitle = TextStyle(
    fontSize: 21,
    height: 1.3,
    fontWeight: FontWeight.w600,
    color: DreamColors.text,
    letterSpacing: 0.2,
  );
  static const TextStyle section = TextStyle(
    fontSize: 18,
    height: 1.35,
    fontWeight: FontWeight.w600,
    color: DreamColors.text,
  );
  static const TextStyle body = TextStyle(
    fontSize: 16,
    height: 1.5,
    color: DreamColors.text,
  );

  /// 梦正文：行高 1.7，可用思源宋体子集（见 [serifFamily]）。
  static const TextStyle dreamBody = TextStyle(
    fontSize: 16,
    height: 1.7,
    color: DreamColors.text,
  );
  static const TextStyle small = TextStyle(
    fontSize: 13,
    height: 1.45,
    color: DreamColors.textDim,
  );
  static const TextStyle label = TextStyle(
    fontSize: 13,
    height: 1.2,
    fontWeight: FontWeight.w600,
    color: DreamColors.textDim,
    letterSpacing: 0.4,
  );

  /// 梦正文与卡片可用的衬线字体（思源宋体子集）。
  /// 未随包分发时返回 null，回退系统衬线字体，保证离线可用。
  static const String? serifFamily = null;

  /// 卡片与梦正文的字体族回退链。
  static const List<String> serifFallback = [
    'Noto Serif SC',
    'Source Han Serif SC',
    'serif',
  ];
}

/// 尺寸与间距（4dp 栅格）
class DreamSpace {
  DreamSpace._();
  static const double unit = 4;
  static const double pagePadding = 16;
  static const double cardRadius = 20;
  static const double minTap = 48;
  static const double gap = 12;
  static const double gapL = 20;
}

class DreamTheme {
  DreamTheme._();

  static ThemeData build() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: DreamColors.night,
      colorScheme: const ColorScheme.dark(
        surface: DreamColors.night,
        onSurface: DreamColors.text,
        primary: DreamColors.dream,
        onPrimary: Color(0xFF0B0D1E),
        secondary: DreamColors.moon,
        onSecondary: Color(0xFF07201E),
        error: DreamColors.error,
        onError: Color(0xFF2A0B0C),
        surfaceContainerHighest: DreamColors.raised,
        outline: DreamColors.textDim,
      ),
      // 系统无衬线用于界面（中文由系统字体渲染，避免运行时下载字体）
      fontFamilyFallback: const [
        'Noto Sans CJK SC',
        'Source Han Sans SC',
        'Microsoft YaHei UI',
        'Microsoft YaHei',
        'PingFang SC',
        'sans-serif',
      ],
    );

    final textTheme = base.textTheme.copyWith(
      headlineLarge: DreamType.pageTitle,
      headlineSmall: DreamType.pageTitle,
      titleLarge: DreamType.pageTitle,
      titleMedium: DreamType.section,
      bodyLarge: DreamType.body,
      bodyMedium: DreamType.body,
      bodySmall: DreamType.small,
      labelLarge: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: DreamColors.text,
      ),
      labelSmall: DreamType.small,
    );

    return base.copyWith(
      textTheme: textTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: DreamColors.night,
        surfaceTintColor: Colors.transparent,
        foregroundColor: DreamColors.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: DreamType.pageTitle,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      cardTheme: CardThemeData(
        color: DreamColors.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DreamSpace.cardRadius),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: DreamColors.textDim,
        textColor: DreamColors.text,
        minVerticalPadding: 10,
      ),
      dividerTheme: const DividerThemeData(
        color: DreamColors.hairline,
        thickness: 1,
        space: 1,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF0E192C),
        indicatorColor: DreamColors.dream.withValues(alpha: 0.14),
        surfaceTintColor: Colors.transparent,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final on = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: on ? FontWeight.w600 : FontWeight.w500,
            color: on ? DreamColors.text : DreamColors.textDim,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final on = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: on ? DreamColors.dream : DreamColors.textDim,
          );
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: DreamColors.dream,
          foregroundColor: const Color(0xFF0B0D1E),
          disabledBackgroundColor: DreamColors.raised,
          disabledForegroundColor: DreamColors.textDim,
          minimumSize: const Size(DreamSpace.minTap * 1.4, DreamSpace.minTap),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: DreamColors.text,
          minimumSize: const Size(DreamSpace.minTap, DreamSpace.minTap),
          side: const BorderSide(color: Color(0x33ACBBD3)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: DreamColors.moon,
          minimumSize: const Size(DreamSpace.minTap, DreamSpace.minTap),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(DreamSpace.minTap, DreamSpace.minTap),
          foregroundColor: DreamColors.text,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: DreamColors.card,
        hintStyle: const TextStyle(color: Color(0x99ACBBD3), fontSize: 16),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0x1FACBBD3)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: DreamColors.dream, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: DreamColors.error, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: DreamColors.error, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: DreamColors.raised,
        selectedColor: DreamColors.dream.withValues(alpha: 0.28),
        disabledColor: DreamColors.card,
        side: BorderSide.none,
        labelStyle: const TextStyle(fontSize: 14, color: DreamColors.text),
        secondaryLabelStyle: const TextStyle(
          fontSize: 14,
          color: DreamColors.text,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? DreamColors.dream : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? DreamColors.dream.withValues(alpha: 0.4)
              : null,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: DreamColors.raised,
        contentTextStyle: DreamType.body,
        actionTextColor: DreamColors.moon,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: DreamColors.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: DreamType.section,
        contentTextStyle: DreamType.body,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: DreamColors.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: DreamColors.dream,
        linearTrackColor: DreamColors.raised,
        circularTrackColor: DreamColors.raised,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: DreamColors.raised,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: DreamType.small.copyWith(color: DreamColors.text),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {TargetPlatform.android: ZoomPageTransitionsBuilder()},
      ),
    );
  }
}
