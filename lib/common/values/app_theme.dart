import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mikazsukis_playlist/common/skin_model.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';

class AppTheme {
  static const String fontFamily = 'NotoSansSC';
  static const Color defaultSeed = Color(0xFF1ED760);

  static ThemeData get light => buildLight();
  static ThemeData get dark => buildDark();

  static final Map<Object, ThemeData> _lightCache = {};
  static final Map<Object, ThemeData> _darkCache = {};

  static ThemeData _cacheGetOrBuild(
    Map<Object, ThemeData> cache,
    Object key,
    ThemeData Function() builder,
  ) {
    final existing = cache[key];
    if (existing != null) return existing;
    if (cache.length >= 16) {
      cache.remove(cache.keys.first);
    }
    final built = builder();
    cache[key] = built;
    return built;
  }

  /// Shape-morphing [WidgetStateProperty] for buttons:
  /// Pill at rest, morphing to compact rounded rectangle when pressed.
  static WidgetStateProperty<OutlinedBorder> morphingButtonShape({
    bool compact = false,
    double compactRadius = 12,
  }) {
    final rest = compact
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(compactRadius),
          )
        : const StadiumBorder();
    final active = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(compact ? 8 : 12),
    );
    return WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.pressed) ||
          states.contains(WidgetState.selected)) {
        return active;
      }
      return rest;
    });
  }

  static ThemeData buildLight({
    Color? seedColor,
    ColorSchemeStyle schemeStyle = ColorSchemeStyle.expressive,
    UiStylePreset uiStyle = UiStylePreset.expressive,
    PlayerSkin? skin,
    bool overrideSkinColors = false,
    WidgetBuilder? backButtonIconBuilder,
  }) {
    final activeSkin = (skin != null && !skin.isDefault) ? skin : null;
    final key = (
      seedColor?.toARGB32(),
      schemeStyle,
      uiStyle,
      activeSkin,
      overrideSkinColors,
      backButtonIconBuilder,
    );
    return _cacheGetOrBuild(_lightCache, key, () {
      final palette = overrideSkinColors ? null : activeSkin?.palette;
      final resolvedSeed = palette?.seed ?? seedColor ?? defaultSeed;
      final resolvedScheme = palette?.scheme ?? schemeStyle;
      final baseScheme = _scheme(
        resolvedSeed,
        Brightness.light,
        resolvedScheme,
        palette == null,
      );
      final colorScheme = palette?.light.applyTo(baseScheme) ?? baseScheme;
      return _buildTheme(
        colorScheme,
        uiStyle,
        activeSkin,
        backButtonIconBuilder: backButtonIconBuilder,
      );
    });
  }

  static ThemeData buildDark({
    Color? seedColor,
    ColorSchemeStyle schemeStyle = ColorSchemeStyle.expressive,
    UiStylePreset uiStyle = UiStylePreset.expressive,
    PlayerSkin? skin,
    bool overrideSkinColors = false,
    WidgetBuilder? backButtonIconBuilder,
  }) {
    final activeSkin = (skin != null && !skin.isDefault) ? skin : null;
    final key = (
      seedColor?.toARGB32(),
      schemeStyle,
      uiStyle,
      activeSkin,
      overrideSkinColors,
      backButtonIconBuilder,
    );
    return _cacheGetOrBuild(_darkCache, key, () {
      final palette = overrideSkinColors ? null : activeSkin?.palette;
      final resolvedSeed = palette?.seed ?? seedColor ?? defaultSeed;
      final resolvedScheme = palette?.scheme ?? schemeStyle;
      final baseScheme = _scheme(
        resolvedSeed,
        Brightness.dark,
        resolvedScheme,
        palette == null,
      );
      final colorScheme = palette?.dark.applyTo(baseScheme) ?? baseScheme;
      return _buildTheme(
        colorScheme,
        uiStyle,
        activeSkin,
        backButtonIconBuilder: backButtonIconBuilder,
      );
    });
  }

  static ColorScheme _scheme(
    Color seed,
    Brightness brightness,
    ColorSchemeStyle style,
    bool useSelectedColor,
  ) {
    final manual = useSelectedColor && style != ColorSchemeStyle.monochrome;
    // Expressive rotates the primary hue. Keep the selected hue for the
    // entire primary palette, including tonal buttons and selected tabs.
    final variant = !manual
        ? style.variant
        : seed.r == seed.g && seed.g == seed.b
        ? DynamicSchemeVariant.monochrome
        : style == ColorSchemeStyle.expressive
        ? DynamicSchemeVariant.fidelity
        : style.variant;
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: variant,
    );
    if (!manual) return scheme;
    return scheme.copyWith(
      primary: seed,
      onPrimary: contrastingInk(seed),
      surfaceTint: seed,
    );
  }

  static ThemeData _buildTheme(
    ColorScheme colorScheme,
    UiStylePreset uiStyle,
    PlayerSkin? skin, {
    WidgetBuilder? backButtonIconBuilder,
  }) {
    final isDark = colorScheme.brightness == Brightness.dark;
    final actionInk = colorScheme.accentInk;
    final safeFill = colorScheme.safePrimaryFill;
    final onSafeFill = contrastingInk(safeFill);
    final cardRadius = skin?.shape.cardRadius ?? uiStyle.cardRadius;
    final itemRadius = skin?.shape.itemRadius ?? uiStyle.itemRadius;
    final showBorder = skin?.shape.showBorder ?? uiStyle.showBorder;
    final borderWidth = skin?.shape.borderWidth ?? 1.0;
    final buttonStyle =
        skin?.shape.buttonStyle ??
        (uiStyle == UiStylePreset.compact
            ? SkinButtonStyle.rounded
            : SkinButtonStyle.pill);
    final buttonRadius = skin?.shape.buttonRadius ?? 12.0;
    final resolvedFont = skin?.typography.fontFamily ?? fontFamily;
    final titleWeight = skin?.typography.titleWeight ?? FontWeight.w700;
    final cardOpacity = skin?.surface.cardOpacity ?? 1.0;
    final bgFile = skin?.resolveBackgroundFile();
    final bgAsset = skin?.bundledBackgroundAsset;
    final hasBackdrop =
        (bgAsset != null || bgFile != null) &&
        (skin?.surface.backgroundOpacity ?? 0) > 0.001;

    final cardBorder = showBorder
        ? BorderSide(
            color: colorScheme.outlineVariant.withAlpha(140),
            width: borderWidth,
          )
        : BorderSide.none;

    final baseCardColor = (skin == null && uiStyle == UiStylePreset.outlined)
        ? colorScheme.surface
        : colorScheme.surfaceContainerLow;
    final cardColor = cardOpacity < 0.999
        ? baseCardColor.withValues(alpha: cardOpacity)
        : baseCardColor;

    final buttonShape = morphingButtonShape(
      compact: buttonStyle == SkinButtonStyle.rounded,
      compactRadius: buttonRadius,
    );

    final baseTextTheme =
        (isDark ? Typography.material2021().white : Typography.material2021().black)
            .apply(fontFamily: resolvedFont);
    final emphasizedTextTheme = baseTextTheme.copyWith(
      displayLarge: baseTextTheme.displayLarge?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
      ),
      displayMedium: baseTextTheme.displayMedium?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
      ),
      headlineLarge: baseTextTheme.headlineLarge?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
      ),
      headlineMedium: baseTextTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
      ),
      headlineSmall: baseTextTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.35,
      ),
      titleLarge: baseTextTheme.titleLarge?.copyWith(
        fontWeight: titleWeight,
        letterSpacing: -0.25,
      ),
      titleMedium: baseTextTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.15,
      ),
      labelLarge: baseTextTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w700,
      ),
    );

    final skinExtension = AppSkinTheme(
      skinId: skin?.id ?? kDefaultSkinId,
      cardRadius: cardRadius,
      itemRadius: itemRadius,
      cardOpacity: cardOpacity,
      backgroundImageFile: bgFile,
      backgroundAssetPath: bgAsset,
      backgroundFit: skin?.surface.backgroundFit ?? BoxFit.cover,
      backgroundOpacity: hasBackdrop ? skin!.surface.backgroundOpacity : 0.0,
      backgroundBlur: hasBackdrop ? skin!.surface.backgroundBlur : 0.0,
      overlayScrim: skin?.surface.overlayScrim,
      overlayOpacity: skin?.surface.overlayOpacity ?? 0.0,
      lyricActiveColor: skin?.lyrics.activeColor,
      lyricInactiveColor: skin?.lyrics.inactiveColor,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: colorScheme.brightness,
      colorScheme: colorScheme,
      fontFamily: resolvedFont,
      textTheme: emphasizedTextTheme,
      scaffoldBackgroundColor: hasBackdrop
          ? Colors.transparent
          : colorScheme.surface,
      extensions: [skinExtension],
      cardTheme: CardThemeData(
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 4),
        color: cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: cardBorder,
        ),
        clipBehavior: Clip.antiAlias,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return colorScheme.onSurface.withAlpha(30);
            }
            return safeFill;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return colorScheme.onSurface.withAlpha(97);
            }
            return onSafeFill;
          }),
          shape: buttonShape,
          padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(
              horizontal: buttonStyle == SkinButtonStyle.rounded ? 16 : 22,
              vertical: buttonStyle == SkinButtonStyle.rounded ? 11 : 14,
            ),
          ),
          textStyle: WidgetStatePropertyAll(
            TextStyle(
              fontFamily: resolvedFont,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return colorScheme.onSurface.withAlpha(28);
          }
          if (states.contains(WidgetState.selected)) {
            return safeFill;
          }
          return colorScheme.surfaceContainerHighest;
        }),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return colorScheme.onSurface.withAlpha(97);
          }
          if (states.contains(WidgetState.selected)) {
            return onSafeFill;
          }
          return colorScheme.outline;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return colorScheme.outline.withAlpha(180);
        }),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: actionInk,
          shape: const StadiumBorder(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(actionInk),
          shape: buttonShape,
          padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(
              horizontal: buttonStyle == SkinButtonStyle.rounded ? 14 : 20,
              vertical: buttonStyle == SkinButtonStyle.rounded ? 10 : 12,
            ),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          shape: morphingButtonShape(),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: WidgetStateOutlinedBorder.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const StadiumBorder();
          }
          return RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          );
        }),
        side: BorderSide(color: colorScheme.outlineVariant.withAlpha(110)),
        backgroundColor: colorScheme.surfaceContainerLow,
        selectedColor: colorScheme.secondaryContainer,
        labelStyle: TextStyle(
          fontFamily: resolvedFont,
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        insetPadding: const EdgeInsets.fromLTRB(24, 0, 24, 108),
        elevation: 2,
        backgroundColor: colorScheme.surfaceContainerHighest,
        contentTextStyle: TextStyle(
          fontFamily: resolvedFont,
          color: colorScheme.onSurface,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
        shape: StadiumBorder(
          side: BorderSide(color: colorScheme.outlineVariant.withAlpha(110)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHigh,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          borderSide: cardBorder,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          borderSide: BorderSide(color: safeFill, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 12,
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: Colors.transparent,
        indicatorColor: colorScheme.secondaryContainer,
        indicatorShape: buttonStyle == SkinButtonStyle.rounded
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(buttonRadius),
              )
            : const StadiumBorder(),
        selectedIconTheme: IconThemeData(
          color: colorScheme.onSecondaryContainer,
        ),
        unselectedIconTheme: IconThemeData(color: colorScheme.onSurfaceVariant),
        selectedLabelTextStyle: TextStyle(
          fontFamily: resolvedFont,
          fontWeight: FontWeight.w600,
          fontSize: 12,
          color: colorScheme.onSurface,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: resolvedFont,
          fontWeight: FontWeight.w500,
          fontSize: 12,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: safeFill,
        inactiveTrackColor: colorScheme.surfaceContainerHighest,
        thumbColor: safeFill,
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.all(6),
        radius: const Radius.circular(999),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged)) {
            return safeFill.withAlpha(180);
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
          fontFamily: resolvedFont,
          color: colorScheme.onSurface,
          fontSize: 20,
          fontWeight: titleWeight,
        ),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        ),
      ),
      actionIconTheme: backButtonIconBuilder == null
          ? null
          : ActionIconThemeData(
              backButtonIconBuilder: backButtonIconBuilder,
            ),
    );
  }
}
