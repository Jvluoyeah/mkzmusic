import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppTheme {
  static const String fontFamily = 'NotoSansSC';
  static const Color defaultSeed = Color(0xFF1ED760);

  static ThemeData get light => buildLight();
  static ThemeData get dark => buildDark();

  static ThemeData buildLight({
    Color? seedColor,
    ColorSchemeStyle schemeStyle = ColorSchemeStyle.expressive,
    UiStylePreset uiStyle = UiStylePreset.expressive,
  }) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor ?? defaultSeed,
      brightness: Brightness.light,
      dynamicSchemeVariant: schemeStyle.variant,
    );
    return _buildTheme(colorScheme, uiStyle);
  }

  static ThemeData buildDark({
    Color? seedColor,
    ColorSchemeStyle schemeStyle = ColorSchemeStyle.expressive,
    UiStylePreset uiStyle = UiStylePreset.expressive,
  }) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor ?? defaultSeed,
      brightness: Brightness.dark,
      dynamicSchemeVariant: schemeStyle.variant,
    );
    return _buildTheme(colorScheme, uiStyle);
  }

  static ThemeData _buildTheme(ColorScheme colorScheme, UiStylePreset uiStyle) {
    final isDark = colorScheme.brightness == Brightness.dark;
    final cardBorder = uiStyle.showBorder
        ? BorderSide(color: colorScheme.outlineVariant.withAlpha(140), width: 1)
        : BorderSide.none;

    return ThemeData(
      useMaterial3: true,
      brightness: colorScheme.brightness,
      colorScheme: colorScheme,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: colorScheme.surface,
      cardTheme: CardThemeData(
        elevation: 0,
        color: uiStyle == UiStylePreset.outlined
            ? colorScheme.surface
            : colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(uiStyle.cardRadius),
          side: cardBorder,
        ),
        clipBehavior: Clip.antiAlias,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: uiStyle == UiStylePreset.compact
              ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))
              : const StadiumBorder(),
          padding: EdgeInsets.symmetric(
            horizontal: uiStyle == UiStylePreset.compact ? 16 : 22,
            vertical: uiStyle == UiStylePreset.compact ? 11 : 14,
          ),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: uiStyle == UiStylePreset.compact
              ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))
              : const StadiumBorder(),
          padding: EdgeInsets.symmetric(
            horizontal: uiStyle == UiStylePreset.compact ? 14 : 20,
            vertical: uiStyle == UiStylePreset.compact ? 10 : 12,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHigh,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(uiStyle.cardRadius),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(uiStyle.cardRadius),
          borderSide: cardBorder,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(uiStyle.cardRadius),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: Colors.transparent,
        indicatorColor: colorScheme.secondaryContainer,
        indicatorShape: uiStyle == UiStylePreset.compact
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))
            : const StadiumBorder(),
        selectedIconTheme: IconThemeData(color: colorScheme.onSecondaryContainer),
        unselectedIconTheme: IconThemeData(color: colorScheme.onSurfaceVariant),
        selectedLabelTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontWeight: FontWeight.w600,
          fontSize: 12,
          color: colorScheme.onSurface,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontWeight: FontWeight.w500,
          fontSize: 12,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: colorScheme.primary,
        inactiveTrackColor: colorScheme.surfaceContainerHighest,
        thumbColor: colorScheme.primary,
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.all(6),
        radius: const Radius.circular(999),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged)) {
            return colorScheme.primary.withAlpha(180);
          }
          return colorScheme.outlineVariant.withAlpha(140);
        }),
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        backgroundColor: Colors.transparent,
        foregroundColor: colorScheme.onSurface,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: colorScheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        ),
      ),
    );
  }
}
