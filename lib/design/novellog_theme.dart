import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_preferences.dart';
import 'novellog_tokens.dart';

/// Android 12 以降のシステムアクセント色をネイティブチャネル経由で取得します。
abstract final class SystemThemeChannel {
  static const MethodChannel _channel = MethodChannel('novellog/system_theme');

  /// システムのアクセントカラーを取得します。未対応環境やプラグイン未登録時は `null` を返します。
  static Future<Color?> fetchAccentColor() async {
    try {
      final raw = await _channel.invokeMethod<int>('getSystemAccentColor');
      if (raw == null) return null;
      return Color(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

/// Novellog の 5 テーマ・明暗・アクセント・表示密度から `ThemeData` を生成します。
abstract final class NovellogTheme {
  static const Color _defaultFallbackSeed = Color(0xFF4F6B50);

  /// 設定モデルからライト用 `ThemeData` を構築します。
  static ThemeData light(AppPreferences prefs, {Color? systemAccentColor}) {
    return build(
      brightness: Brightness.light,
      colorTheme: prefs.colorTheme,
      accentColor: prefs.accentColor,
      density: prefs.uiDensity,
      systemAccentColor: systemAccentColor,
    );
  }

  /// 設定モデルからダーク用 `ThemeData` を構築します。
  static ThemeData dark(AppPreferences prefs, {Color? systemAccentColor}) {
    return build(
      brightness: Brightness.dark,
      colorTheme: prefs.colorTheme,
      accentColor: prefs.accentColor,
      density: prefs.uiDensity,
      systemAccentColor: systemAccentColor,
    );
  }

  /// 指定されたテーマ・明暗・アクセント・表示密度に応じた `ThemeData` を構築します。
  static ThemeData build({
    required Brightness brightness,
    required NovellogColorTheme colorTheme,
    required NovellogAccentColor accentColor,
    required NovellogUiDensity density,
    Color? systemAccentColor,
  }) {
    final palette = _resolvePalette(
      brightness: brightness,
      colorTheme: colorTheme,
      accentColor: accentColor,
      systemAccentColor: systemAccentColor,
    );

    final colorScheme = palette.colorScheme;
    final spacing = NovellogSpacingTokens.forDensity(density);
    const radius = NovellogRadiusTokens();

    final tokens = NovellogTokens(
      editorCanvas: palette.editorCanvas,
      editorText: palette.editorText,
      editorRubyText: colorScheme.onSurfaceVariant,
      editorSelection: colorScheme.primary.withValues(
        alpha: brightness == Brightness.dark ? 0.30 : 0.22,
      ),
      hairlineBorder: colorScheme.outlineVariant,
      cardSurface: palette.cardSurface,
      subtleSurface: colorScheme.surfaceContainerLow,
      diff: NovellogDiffColors.forBrightness(brightness),
      status: NovellogStatusColors.forBrightness(brightness),
      graphPalette: NovellogTokens.graphPaletteForBrightness(brightness),
      radius: radius,
      spacing: spacing,
    );

    final visualDensity = switch (density) {
      NovellogUiDensity.compact => const VisualDensity(
        horizontal: -1.5,
        vertical: -1.5,
      ),
      NovellogUiDensity.standard => VisualDensity.standard,
      NovellogUiDensity.comfortable => const VisualDensity(
        horizontal: 1.0,
        vertical: 1.0,
      ),
    };

    final buttonRadius = BorderRadius.circular(8.0);
    final minTapSize = Size(spacing.minTapTarget, spacing.minTapTarget);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      dividerColor: tokens.hairlineBorder,
      visualDensity: visualDensity,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colorScheme.primary,
        selectionColor: tokens.editorSelection,
        selectionHandleColor: colorScheme.primary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: spacing.toolbarHeight,
        shape: Border(
          bottom: BorderSide(color: tokens.hairlineBorder, width: 1),
        ),
      ),
      cardTheme: CardThemeData(
        color: tokens.cardSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: radius.mediumBorderRadius,
          side: BorderSide(color: tokens.hairlineBorder, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: radius.largeBorderRadius,
          side: BorderSide(color: tokens.hairlineBorder, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: radius.sheetBorderRadius),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: colorScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: radius.mediumBorderRadius,
          side: BorderSide(color: tokens.hairlineBorder, width: 1),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: spacing.bottomNavHeight,
        backgroundColor: colorScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: colorScheme.secondaryContainer,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colorScheme.surfaceContainerLow,
        indicatorColor: colorScheme.secondaryContainer,
      ),
      dividerTheme: DividerThemeData(
        color: tokens.hairlineBorder,
        thickness: 1,
        space: 1,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colorScheme.surfaceContainerLow,
        selectedColor: colorScheme.secondaryContainer,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: buttonRadius),
        side: BorderSide(color: tokens.hairlineBorder, width: 1),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: minTapSize,
          shape: RoundedRectangleBorder(borderRadius: buttonRadius),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: minTapSize,
          side: BorderSide(color: tokens.hairlineBorder, width: 1),
          shape: RoundedRectangleBorder(borderRadius: buttonRadius),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: Size(spacing.minTapTarget, spacing.minTapTarget),
          shape: RoundedRectangleBorder(borderRadius: buttonRadius),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: minTapSize,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: buttonRadius),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: minTapSize),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.subtleSurface,
        border: OutlineInputBorder(
          borderRadius: radius.mediumBorderRadius,
          borderSide: BorderSide(color: tokens.hairlineBorder, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius.mediumBorderRadius,
          borderSide: BorderSide(color: tokens.hairlineBorder, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius.mediumBorderRadius,
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: radius.mediumBorderRadius),
      ),
      tabBarTheme: TabBarThemeData(
        dividerColor: tokens.hairlineBorder,
        indicatorColor: colorScheme.primary,
        labelColor: colorScheme.primary,
        unselectedLabelColor: colorScheme.onSurfaceVariant,
      ),
      listTileTheme: ListTileThemeData(
        minVerticalPadding: spacing.listTileVerticalPadding,
        shape: RoundedRectangleBorder(borderRadius: radius.mediumBorderRadius),
      ),
      extensions: [tokens],
    );
  }

  static _ResolvedPalette _resolvePalette({
    required Brightness brightness,
    required NovellogColorTheme colorTheme,
    required NovellogAccentColor accentColor,
    required Color? systemAccentColor,
  }) {
    final seed = _resolveSeedColor(
      colorTheme: colorTheme,
      accentColor: accentColor,
      systemAccentColor: systemAccentColor,
    );
    final isMonochrome =
        accentColor == NovellogAccentColor.monochrome ||
        (colorTheme == NovellogColorTheme.graphite &&
            accentColor == NovellogAccentColor.themeDefault);

    final baseScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: isMonochrome
          ? DynamicSchemeVariant.monochrome
          : DynamicSchemeVariant.tonalSpot,
    );

    final isDark = brightness == Brightness.dark;

    switch (colorTheme) {
      case NovellogColorTheme.paper:
        final scheme = isDark
            ? baseScheme.copyWith(
                surface: const Color(0xFF181613),
                onSurface: const Color(0xFFEDE8DF),
                onSurfaceVariant: const Color(0xFFB8B0A4),
                surfaceContainerLowest: const Color(0xFF12100E),
                surfaceContainerLow: const Color(0xFF201D19),
                surfaceContainer: const Color(0xFF27231E),
                surfaceContainerHigh: const Color(0xFF302B25),
                surfaceContainerHighest: const Color(0xFF3A342D),
                outlineVariant: const Color(0xFF3D372F),
              )
            : baseScheme.copyWith(
                surface: const Color(0xFFFBF9F4),
                onSurface: const Color(0xFF22201C),
                onSurfaceVariant: const Color(0xFF5C574E),
                surfaceContainerLowest: const Color(0xFFFFFFFF),
                surfaceContainerLow: const Color(0xFFF5F2EA),
                surfaceContainer: const Color(0xFFEFECE2),
                surfaceContainerHigh: const Color(0xFFE7E3D7),
                surfaceContainerHighest: const Color(0xFFDFDBD0),
                outlineVariant: const Color(0xFFDDD7CA),
              );
        return _ResolvedPalette(
          colorScheme: scheme,
          editorCanvas: isDark
              ? const Color(0xFF1A1815)
              : const Color(0xFFFCFBF7),
          editorText: scheme.onSurface,
          cardSurface: isDark
              ? const Color(0xFF201D19)
              : const Color(0xFFFFFFFF),
        );

      case NovellogColorTheme.graphite:
        final scheme = isDark
            ? baseScheme.copyWith(
                surface: const Color(0xFF16181B),
                onSurface: const Color(0xFFE8EBEF),
                onSurfaceVariant: const Color(0xFFAAB2BD),
                surfaceContainerLowest: const Color(0xFF101214),
                surfaceContainerLow: const Color(0xFF1D2024),
                surfaceContainer: const Color(0xFF24282D),
                surfaceContainerHigh: const Color(0xFF2C3137),
                surfaceContainerHighest: const Color(0xFF353B42),
                outlineVariant: const Color(0xFF363C44),
              )
            : baseScheme.copyWith(
                surface: const Color(0xFFF6F7F8),
                onSurface: const Color(0xFF1B1E23),
                onSurfaceVariant: const Color(0xFF545B66),
                surfaceContainerLowest: const Color(0xFFFFFFFF),
                surfaceContainerLow: const Color(0xFFEFF1F3),
                surfaceContainer: const Color(0xFFE7EAEE),
                surfaceContainerHigh: const Color(0xFFDFE3E8),
                surfaceContainerHighest: const Color(0xFFD6DBE1),
                outlineVariant: const Color(0xFFD1D6DD),
              );
        return _ResolvedPalette(
          colorScheme: scheme,
          editorCanvas: isDark
              ? const Color(0xFF191B1F)
              : const Color(0xFFFAFAFB),
          editorText: scheme.onSurface,
          cardSurface: isDark
              ? const Color(0xFF1D2024)
              : const Color(0xFFFFFFFF),
        );

      case NovellogColorTheme.midnight:
        final scheme = isDark
            ? baseScheme.copyWith(
                surface: const Color(0xFF0F141E),
                onSurface: const Color(0xFFE4EAF5),
                onSurfaceVariant: const Color(0xFFA3B1C8),
                surfaceContainerLowest: const Color(0xFF0A0E16),
                surfaceContainerLow: const Color(0xFF151C2A),
                surfaceContainer: const Color(0xFF1B2435),
                surfaceContainerHigh: const Color(0xFF222D42),
                surfaceContainerHighest: const Color(0xFF2A374F),
                outlineVariant: const Color(0xFF2E3B52),
              )
            : baseScheme.copyWith(
                surface: const Color(0xFFF3F6FA),
                onSurface: const Color(0xFF162030),
                onSurfaceVariant: const Color(0xFF4A586E),
                surfaceContainerLowest: const Color(0xFFFFFFFF),
                surfaceContainerLow: const Color(0xFFEAF0F7),
                surfaceContainer: const Color(0xFFE2E9F2),
                surfaceContainerHigh: const Color(0xFFD8E1ED),
                surfaceContainerHighest: const Color(0xFFCFD9E7),
                outlineVariant: const Color(0xFFC8D3E3),
              );
        return _ResolvedPalette(
          colorScheme: scheme,
          editorCanvas: isDark
              ? const Color(0xFF111724)
              : const Color(0xFFF7F9FC),
          editorText: scheme.onSurface,
          cardSurface: isDark
              ? const Color(0xFF151C2A)
              : const Color(0xFFFFFFFF),
        );

      case NovellogColorTheme.oled:
        final scheme = isDark
            ? baseScheme.copyWith(
                surface: const Color(0xFF000000),
                onSurface: const Color(0xFFF2F2F2),
                onSurfaceVariant: const Color(0xFFA6A6AE),
                surfaceContainerLowest: const Color(0xFF000000),
                surfaceContainerLow: const Color(0xFF0C0C0E),
                surfaceContainer: const Color(0xFF141417),
                surfaceContainerHigh: const Color(0xFF1C1C20),
                surfaceContainerHighest: const Color(0xFF25252A),
                outlineVariant: const Color(0xFF2C2C33),
              )
            : baseScheme.copyWith(
                surface: const Color(0xFFFFFFFF),
                onSurface: const Color(0xFF111111),
                onSurfaceVariant: const Color(0xFF4F4F4F),
                surfaceContainerLowest: const Color(0xFFFFFFFF),
                surfaceContainerLow: const Color(0xFFF5F5F5),
                surfaceContainer: const Color(0xFFEEEEEE),
                surfaceContainerHigh: const Color(0xFFE5E5E5),
                surfaceContainerHighest: const Color(0xFFDCDCDC),
                outlineVariant: const Color(0xFFD0D0D0),
              );
        return _ResolvedPalette(
          colorScheme: scheme,
          editorCanvas: isDark
              ? const Color(0xFF000000)
              : const Color(0xFFFFFFFF),
          editorText: scheme.onSurface,
          cardSurface: isDark
              ? const Color(0xFF0C0C0E)
              : const Color(0xFFFFFFFF),
        );

      case NovellogColorTheme.materialYou:
        return _ResolvedPalette(
          colorScheme: baseScheme,
          editorCanvas: baseScheme.surfaceContainerLowest,
          editorText: baseScheme.onSurface,
          cardSurface: isDark
              ? baseScheme.surfaceContainerLow
              : baseScheme.surfaceContainerLowest,
        );
    }
  }

  static Color _resolveSeedColor({
    required NovellogColorTheme colorTheme,
    required NovellogAccentColor accentColor,
    required Color? systemAccentColor,
  }) {
    if (accentColor.seedColor != null) {
      return accentColor.seedColor!;
    }
    return switch (colorTheme) {
      NovellogColorTheme.paper => const Color(0xFF4F6B50),
      NovellogColorTheme.graphite => const Color(0xFF4A5058),
      NovellogColorTheme.midnight => const Color(0xFF486599),
      NovellogColorTheme.oled => const Color(0xFF5D7A6E),
      NovellogColorTheme.materialYou =>
        systemAccentColor ?? _defaultFallbackSeed,
    };
  }
}

class _ResolvedPalette {
  const _ResolvedPalette({
    required this.colorScheme,
    required this.editorCanvas,
    required this.editorText,
    required this.cardSurface,
  });

  final ColorScheme colorScheme;
  final Color editorCanvas;
  final Color editorText;
  final Color cardSurface;
}
