import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 纸色页面与松墨正文。朱橙表示首要操作，青绿表示关联资料。
class DreamColors {
  DreamColors._();
  static const sage = Color(0xFFE6EFE5);
  static const apricot = Color(0xFFFFEADB);
  static const gold = Color(0xFFAD4C19);

  static const Color night = Color(0xFFFCF8EF); // 暖白纸色
  static const Color card = Color(0xFFFFFEFA); // 卡片
  static const Color raised = Color(0xFFF1EDE1); // 抬升表面
  static const Color dream = Color(0xFFBD461D); // 朱橙 主要操作
  static const Color moon = Color(0xFF136453); // 青绿 来源链接
  static const Color text = Color(0xFF183F38); // 主文字
  static const Color textDim = Color(0xFF616C64); // 辅助文字
  static const Color success = Color(0xFF227151);
  static const Color warning = Color(0xFF915614);
  static const Color error = Color(0xFFB42828);

  static const Color hairline = Color(0x20594E32); // 分隔线（辅助文字 8%）
  static const Color scrim = Color(0x99213731);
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
    fontSize: 17,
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
      brightness: Brightness.light,
      scaffoldBackgroundColor: DreamColors.night,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: DreamColors.moon,
            brightness: Brightness.light,
          ).copyWith(
            surface: DreamColors.night,
            onSurface: DreamColors.text,
            primary: DreamColors.dream,
            onPrimary: Color(0xFFFFFFFF),
            secondary: DreamColors.moon,
            onSecondary: Color(0xFFFFFFFF),
            error: DreamColors.error,
            onError: Color(0xFFFFFFFF),
            surfaceContainerHighest: DreamColors.raised,
            surfaceContainerLow: DreamColors.card,
            surfaceContainer: DreamColors.card,
            secondaryContainer: const Color(0xFFDBECE0),
            onSecondaryContainer: DreamColors.text,
            primaryContainer: const Color(0xFFFFE5CF),
            onPrimaryContainer: DreamColors.gold,
            inverseSurface: DreamColors.text,
            onInverseSurface: DreamColors.card,
            outlineVariant: const Color(0xFFD4D6C9),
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
      canvasColor: DreamColors.night,
      expansionTileTheme: const ExpansionTileThemeData(
        shape: Border(),
        collapsedShape: Border(),
        iconColor: DreamColors.moon,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          side: const WidgetStatePropertyAll(
            BorderSide(color: DreamColors.hairline),
          ),
          foregroundColor: const WidgetStatePropertyAll(DreamColors.text),
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? DreamColors.sage
                : DreamColors.card,
          ),
        ),
      ),
      textTheme: textTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: DreamColors.night,
        surfaceTintColor: Colors.transparent,
        foregroundColor: DreamColors.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: DreamType.pageTitle,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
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
        backgroundColor: const Color(0xFFFFFDF8),
        indicatorColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        height: 66,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final on = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: on ? FontWeight.w600 : FontWeight.w500,
            color: on ? DreamColors.dream : DreamColors.textDim,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final on = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 25,
            color: on ? DreamColors.dream : DreamColors.textDim,
          );
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: DreamColors.dream,
          foregroundColor: const Color(0xFFFFFFFF),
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
          side: const BorderSide(color: Color(0x425F7262)),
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
        hintStyle: const TextStyle(color: Color(0xFF747B70), fontSize: 16),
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
          borderSide: const BorderSide(color: Color(0x30718571)),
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
        selectedColor: DreamColors.apricot,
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
        backgroundColor: DreamColors.card,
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
