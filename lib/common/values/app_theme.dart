import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mikazsukis_playlist/common/skin_model.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';

/// Builds a smooth iOS-style continuous superellipse ([ContinuousRectangleBorder])
/// matching the visual curvature of a circular [radius], while keeping small
/// radii (`<= 10dp`) crisp and full pills (`>= 900dp`) as [StadiumBorder].
OutlinedBorder squircleShape(
  double radius, {
  BorderSide side = BorderSide.none,
}) {
  if (radius <= 0) {
    return RoundedRectangleBorder(borderRadius: BorderRadius.zero, side: side);
  }
  if (radius >= 900) {
    return StadiumBorder(side: side);
  }
  if (radius <= 10) {
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: side,
    );
  }
  final continuous = (radius * 1.9).clamp(0.0, 96.0);
  return ContinuousRectangleBorder(
    borderRadius: BorderRadius.circular(continuous),
    side: side,
  );
}

/// Asymmetric variant of [squircleShape] for vertical sheets and segmented
/// card stacks (e.g. `22dp` outer continuous corners paired with `6dp` inner
/// corners).
OutlinedBorder squircleShapeFromBorderRadius(
  BorderRadius borderRadius, {
  BorderSide side = BorderSide.none,
}) {
  final corners = [
    borderRadius.topLeft,
    borderRadius.topRight,
    borderRadius.bottomLeft,
    borderRadius.bottomRight,
  ];
  final allPill = corners.every((r) => r.x >= 900 && r.y >= 900);
  if (allPill) return StadiumBorder(side: side);

  final maxCorner = corners.fold<double>(
    0,
    (prev, r) => r.x > prev
        ? r.x
        : (r.y > prev ? r.y : prev),
  );
  if (maxCorner <= 10) {
    return RoundedRectangleBorder(borderRadius: borderRadius, side: side);
  }

  Radius scale(Radius r) {
    if (r.x <= 0 && r.y <= 0) return Radius.zero;
    if (r.x <= 10 && r.y <= 10) return r;
    return Radius.elliptical(
      (r.x * 1.9).clamp(0.0, 96.0),
      (r.y * 1.9).clamp(0.0, 96.0),
    );
  }

  return ContinuousRectangleBorder(
    borderRadius: BorderRadius.only(
      topLeft: scale(borderRadius.topLeft),
      topRight: scale(borderRadius.topRight),
      bottomLeft: scale(borderRadius.bottomLeft),
      bottomRight: scale(borderRadius.bottomRight),
    ),
    side: side,
  );
}

/// Responsive layout rhythm tokens shared across mobile (`< 600dp`) and desktop
/// views so page margins, card padding, and section spacing stay harmonious.
class AppLayoutMetrics {
  final bool compact;
  final double pageHorizontal;
  final double pageTop;
  final double cardPadding;
  final double sectionGap;
  final double cardGap;
  final double headerGap;

  const AppLayoutMetrics({
    required this.compact,
    required this.pageHorizontal,
    required this.pageTop,
    required this.cardPadding,
    required this.sectionGap,
    required this.cardGap,
    required this.headerGap,
  });

  static const AppLayoutMetrics _compact = AppLayoutMetrics(
    compact: true,
    pageHorizontal: 12.0,
    pageTop: 14.0,
    cardPadding: 15.0,
    sectionGap: 14.0,
    cardGap: 10.0,
    headerGap: 8.0,
  );

  static const AppLayoutMetrics _desktop = AppLayoutMetrics(
    compact: false,
    pageHorizontal: 24.0,
    pageTop: 20.0,
    cardPadding: 22.0,
    sectionGap: 18.0,
    cardGap: 14.0,
    headerGap: 10.0,
  );

  static AppLayoutMetrics forWidth(double width) =>
      width < 600 ? _compact : _desktop;

  static AppLayoutMetrics of(BuildContext context) =>
      forWidth(MediaQuery.sizeOf(context).width);
}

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
    final refined = _refineSurfaces(scheme, style);
    if (!manual) return refined;
    return refined.copyWith(
      primary: seed,
      onPrimary: contrastingInk(seed),
      surfaceTint: seed,
    );
  }

  /// Calibrates L0 (`surface`) -> L1 (`surfaceContainerLow`) -> L2
  /// (`surfaceContainerHigh`) -> L3 (`surfaceContainerHighest`) tonal steps
  /// for crisp card-over-canvas separation in both dark and light modes.
  static ColorScheme _refineSurfaces(
    ColorScheme base,
    ColorSchemeStyle style,
  ) {
    final isMono = style == ColorSchemeStyle.monochrome;
    if (base.brightness == Brightness.dark) {
      if (isMono) {
        return base.copyWith(
          surface: const Color(0xFF0C0D10),
          surfaceContainerLowest: const Color(0xFF121418),
          surfaceContainerLow: const Color(0xFF17191F),
          surfaceContainer: const Color(0xFF1D2027),
          surfaceContainerHigh: const Color(0xFF232730),
          surfaceContainerHighest: const Color(0xFF2D323D),
        );
      }
      return base.copyWith(
        surface: Color.lerp(const Color(0xFF0D0F12), base.surface, 0.36)!,
        surfaceContainerLowest: Color.lerp(
          const Color(0xFF13151A),
          base.surfaceContainerLowest,
          0.40,
        )!,
        surfaceContainerLow: Color.lerp(
          const Color(0xFF171A20),
          base.surfaceContainerLow,
          0.44,
        )!,
        surfaceContainer: Color.lerp(
          const Color(0xFF1D2128),
          base.surfaceContainer,
          0.46,
        )!,
        surfaceContainerHigh: Color.lerp(
          const Color(0xFF232830),
          base.surfaceContainerHigh,
          0.48,
        )!,
        surfaceContainerHighest: Color.lerp(
          const Color(0xFF2D333E),
          base.surfaceContainerHighest,
          0.50,
        )!,
      );
    }

    if (isMono) {
      return base.copyWith(
        surface: const Color(0xFFF2F4F7),
        surfaceContainerLowest: const Color(0xFFFFFFFF),
        surfaceContainerLow: const Color(0xFFFCFDFF),
        surfaceContainer: const Color(0xFFEDEFF4),
        surfaceContainerHigh: const Color(0xFFE5E9F0),
        surfaceContainerHighest: const Color(0xFFD9DFE9),
      );
    }
    return base.copyWith(
      surface: Color.lerp(
        const Color(0xFFF3F5F8),
        base.surfaceContainerLow,
        0.40,
      )!,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Color.lerp(
        Colors.white,
        base.surfaceContainerLowest,
        0.35,
      )!,
      surfaceContainer: Color.lerp(
        const Color(0xFFECEFF4),
        base.surfaceContainer,
        0.48,
      )!,
      surfaceContainerHigh: Color.lerp(
        const Color(0xFFE5EAF1),
        base.surfaceContainerHigh,
        0.50,
      )!,
      surfaceContainerHighest: Color.lerp(
        const Color(0xFFD9E0EB),
        base.surfaceContainerHighest,
        0.52,
      )!,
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
        : BorderSide(
            color: colorScheme.outlineVariant.withAlpha(isDark ? 48 : 68),
            width: 0.8,
          );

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
        shape: squircleShape(cardRadius, side: cardBorder),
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
        shape: squircleShape(26),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: squircleShapeFromBorderRadius(
          const BorderRadius.vertical(top: Radius.circular(28)),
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
