import 'package:material_ui/material_ui.dart';

/// Material You 的回退种子色；设备支持动态取色时由系统配色覆盖。
const Color appSeedColor = Color(0xFF6750A4);

/// 全局主字体：Google Sans Flex（SIL OFL 1.1）。
const String appFontFamily = 'Google Sans Flex';

/// Google Sans Flex 不包含 CJK 字形，中文回退到各平台高质量无衬线字体。
const List<String> appFontFallback = [
  'Microsoft YaHei UI',
  'PingFang SC',
  'Noto Sans CJK SC',
  'Noto Sans SC',
  'sans-serif',
];

/// 代码编辑器与代码块使用的等宽字体，并保留中文回退。
const String appCodeFontFamily = 'Consolas';
const List<String> appCodeFontFallback = <String>[
  ...appFontFallback,
  'Cascadia Mono',
  'Menlo',
  'Monaco',
  'Roboto Mono',
  'Courier New',
  'monospace',
];

/// Material Design 3 形状比例：4 / 8 / 12 / 16 / 28 / full。
abstract final class AppRadii {
  static const double small = 8;
  static const double medium = 12;
  static const double large = 16;
  static const double extraLarge = 28;
  static const double full = 999;

  static const BorderRadius smallAll = BorderRadius.all(Radius.circular(small));
  static const BorderRadius mediumAll = BorderRadius.all(
    Radius.circular(medium),
  );
  static const BorderRadius largeAll = BorderRadius.all(Radius.circular(large));
  static const BorderRadius extraLargeAll = BorderRadius.all(
    Radius.circular(extraLarge),
  );
  static const BorderRadius fullAll = BorderRadius.all(Radius.circular(full));

  /// 发出的消息：一侧小圆角作为指向，其余使用 extra-large。
  static const BorderRadius outgoingBubble = BorderRadius.only(
    topLeft: Radius.circular(extraLarge),
    topRight: Radius.circular(extraLarge),
    bottomLeft: Radius.circular(extraLarge),
    bottomRight: Radius.circular(small),
  );

  /// 收到的消息：左上角小圆角，其余使用 extra-large。
  static const BorderRadius incomingBubble = BorderRadius.only(
    topLeft: Radius.circular(small),
    topRight: Radius.circular(extraLarge),
    bottomLeft: Radius.circular(extraLarge),
    bottomRight: Radius.circular(extraLarge),
  );
}

/// Material Design 3 间距比例，基于 8dp 网格。
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

extension AppThemeContext on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get texts => Theme.of(this).textTheme;
}

/// 没有系统动态色时的回退方案：从种子色生成完整 Material You 色调。
ColorScheme buildSeedScheme(
  Brightness brightness, {
  double contrastLevel = 0.0,
}) {
  return ColorScheme.fromSeed(
    seedColor: appSeedColor,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.expressive,
    contrastLevel: contrastLevel,
  );
}

/// 由 [ColorScheme] 构建 Material Design 3 / Material You 主题。
///
/// 所有界面组件的颜色、排版与形状都从该主题读取，便于动态取色与深色模式
/// 自动切换。按钮启用 `material_ui` 1.14 的 Expressive 样式，排版使用
/// 2025 强调字阶（例如 `titleLargeEmphasized`）。
ThemeData buildAppTheme({
  ColorScheme? colorScheme,
  Brightness brightness = Brightness.light,
  double contrastLevel = 0.0,
}) {
  final ColorScheme scheme =
      colorScheme ?? buildSeedScheme(brightness, contrastLevel: contrastLevel);
  final Typography typography = Typography.material2025(colorScheme: scheme);

  final OutlineInputBorder outlined = OutlineInputBorder(
    borderRadius: AppRadii.mediumAll,
    borderSide: BorderSide(color: scheme.outlineVariant),
  );

  return ThemeData(
    colorScheme: scheme,
    typography: typography,
    fontFamily: appFontFamily,
    fontFamilyFallback: appFontFallback,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    scaffoldBackgroundColor: scheme.surface,
    canvasColor: scheme.surface,
    dividerColor: scheme.outlineVariant,
    splashFactory: InkSparkle.splashFactory,
    hoverColor: scheme.onSurface.withValues(alpha: 0.08),
    focusColor: scheme.primary.withValues(alpha: 0.12),
    highlightColor: Colors.transparent,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: scheme.primary,
      selectionColor: scheme.primary.withValues(alpha: 0.32),
      selectionHandleColor: scheme.primary,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    filledButtonTheme: const FilledButtonThemeData(
      variant: StyleVariant.material3Expressive,
    ),
    elevatedButtonTheme: const ElevatedButtonThemeData(
      variant: StyleVariant.material3Expressive,
    ),
    outlinedButtonTheme: const OutlinedButtonThemeData(
      variant: StyleVariant.material3Expressive,
    ),
    textButtonTheme: const TextButtonThemeData(
      variant: StyleVariant.material3Expressive,
    ),
    iconButtonTheme: const IconButtonThemeData(
      variant: StyleVariant.material3Expressive,
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.extraLargeAll),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: scheme.surfaceContainerHighest,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: TextStyle(color: scheme.onSurfaceVariant),
      floatingLabelStyle: TextStyle(color: scheme.primary),
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      helperStyle: TextStyle(color: scheme.onSurfaceVariant),
      errorStyle: TextStyle(color: scheme.error),
      prefixIconColor: scheme.onSurfaceVariant,
      suffixIconColor: scheme.onSurfaceVariant,
      border: outlined,
      enabledBorder: outlined,
      disabledBorder: OutlineInputBorder(
        borderRadius: AppRadii.mediumAll,
        borderSide: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: AppRadii.mediumAll,
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: AppRadii.mediumAll,
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: AppRadii.mediumAll,
        borderSide: BorderSide(color: scheme.error, width: 2),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      modalBackgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: true,
      dragHandleColor: scheme.onSurfaceVariant,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.extraLarge),
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.extraLargeAll),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      indicatorColor: scheme.secondaryContainer,
      selectedIconTheme: IconThemeData(color: scheme.onSecondaryContainer),
      selectedLabelTextStyle: TextStyle(
        color: scheme.onSurface,
        fontWeight: FontWeight.w700,
        fontFamily: appFontFamily,
        fontFamilyFallback: appFontFallback,
      ),
      unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      unselectedLabelTextStyle: TextStyle(
        color: scheme.onSurfaceVariant,
        fontFamily: appFontFamily,
        fontFamilyFallback: appFontFallback,
      ),
      useIndicator: true,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: TextStyle(
        color: scheme.onInverseSurface,
        fontFamily: appFontFamily,
        fontFamilyFallback: appFontFallback,
      ),
      actionTextColor: scheme.inversePrimary,
      elevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.mediumAll),
    ),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 500),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: 1,
      space: 1,
    ),
  );
}
