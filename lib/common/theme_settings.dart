import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lyric_color_scheme.dart';

export 'lyric_color_scheme.dart';

// Equal black/white WCAG contrast at sqrt(1.05 * .05) - .05.
Color contrastingInk(Color background) =>
    background.computeLuminance() > 0.1791287847 ? Colors.black : Colors.white;

extension ReadableAccent on ColorScheme {
  // Keep filled controls exact. Only adjust ink drawn directly on the surface.
  Color get accentInk {
    final base = surface.computeLuminance() + .05;
    for (var step = 0; step < 10; step++) {
      final candidate = step == 0 ? primary : Color.lerp(primary, onSurface, step / 10)!;
      final ink = candidate.computeLuminance() + .05;
      if ((ink > base ? ink / base : base / ink) >= 4.5) return candidate;
    }
    return onSurface;
  }

  /// High-contrast fill for switches, filled buttons, sliders, and progress
  /// bars. Preserves [primary] verbatim when it has >= 3.0 contrast against
  /// [surface], falling back to [accentInk] when a near-white/near-black seed
  /// would otherwise blend into the background.
  Color get safePrimaryFill {
    final p = primary.computeLuminance() + 0.05;
    final s = surface.computeLuminance() + 0.05;
    final ratio = p > s ? p / s : s / p;
    return ratio >= 3.0 ? primary : accentInk;
  }
}

String colorCode(Color color) =>
    '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

Color? parseColorCode(String text) {
  var hex = text.trim().replaceFirst(RegExp(r'^(#|0[xX])'), '');
  if (hex.length == 3) hex = hex.split('').map((c) => c + c).join();
  if (!RegExp(r'^[a-fA-F0-9]{6}$').hasMatch(hex)) return null;
  return Color(0xff000000 | int.parse(hex, radix: 16));
}

class ThemeColorPreset {
  final String id;
  final String name;
  final Color color;

  const ThemeColorPreset({
    required this.id,
    required this.name,
    required this.color,
  });
}

enum UiStylePreset {
  expressive('expressive', '灵动圆润', '柔和圆润的大圆角与舒适的色调层次', 26, 20, false),
  outlined('outlined', '通透描边', '清晰精致边框与平衡圆角', 16, 14, true),
  compact('compact', '紧凑桌面', '利落圆角与更高信息密度', 12, 10, true);

  final String id;
  final String label;
  final String description;
  final double cardRadius;
  final double itemRadius;
  final bool showBorder;

  const UiStylePreset(
    this.id,
    this.label,
    this.description,
    this.cardRadius,
    this.itemRadius,
    this.showBorder,
  );

  static UiStylePreset fromId(String? id) {
    return UiStylePreset.values.firstWhere(
      (e) => e.id == id,
      orElse: () => UiStylePreset.expressive,
    );
  }
}

enum ColorSchemeStyle {
  expressive('expressive', '灵动表现', DynamicSchemeVariant.expressive),
  vibrant('vibrant', '鲜明撞色', DynamicSchemeVariant.vibrant),
  tonalSpot('tonalSpot', '柔和雅致', DynamicSchemeVariant.tonalSpot),
  monochrome('monochrome', '极简黑白', DynamicSchemeVariant.monochrome);

  final String id;
  final String label;
  final DynamicSchemeVariant variant;

  const ColorSchemeStyle(this.id, this.label, this.variant);

  static ColorSchemeStyle fromId(String? id) {
    return ColorSchemeStyle.values.firstWhere(
      (e) => e.id == id,
      orElse: () => ColorSchemeStyle.expressive,
    );
  }
}

enum DesktopLyricsMode {
  floating('floating', '横排', '纯文字描边无黑框，悬停浮现控制条，支持自由拖动与锁定穿透'),
  vertical('vertical', '竖排', '从上到下阅读，原文在右，译文在左。拖动歌词可调整位置。'),
  taskbar('taskbar', '任务栏', '直接内嵌到 Windows 任务栏中，全屏自动隐藏且可左右拖动');

  final String id;
  final String label;
  final String description;

  const DesktopLyricsMode(this.id, this.label, this.description);

  static DesktopLyricsMode fromId(String? id) {
    return DesktopLyricsMode.values.firstWhere(
      (e) => e.id == id,
      orElse: () => DesktopLyricsMode.floating,
    );
  }
}

enum BottomBarStyle {
  floating('floating', '悬浮', '胶囊悬浮于内容上方，支持液态玻璃透视'),
  fixed('fixed', '固定', '贴合底部的经典导航栏，层次稳重');

  final String id;
  final String label;
  final String description;

  const BottomBarStyle(this.id, this.label, this.description);

  static BottomBarStyle fromId(String? id) {
    return BottomBarStyle.values.firstWhere(
      (e) => e.id == id,
      orElse: () => BottomBarStyle.floating,
    );
  }
}

enum LiquidGlassLevel {
  off('off', '无', '关闭实时模糊，纯色分层，功耗最低'),
  standard('standard', '标准', '柔和毛玻璃模糊与细微高光描边'),
  ultra('ultra', '极致', '高强度折射模糊与双层镜面边缘高光');

  final String id;
  final String label;
  final String description;

  const LiquidGlassLevel(this.id, this.label, this.description);

  static LiquidGlassLevel fromId(String? id) {
    return LiquidGlassLevel.values.firstWhere(
      (e) => e.id == id,
      orElse: () => LiquidGlassLevel.standard,
    );
  }
}

const List<ThemeColorPreset> kThemeColorPresets = [
  ThemeColorPreset(id: 'emerald', name: '翡翠绿', color: Color(0xFF1ED760)),
  ThemeColorPreset(id: 'crimson', name: '网易红', color: Color(0xFFE60026)),
  ThemeColorPreset(id: 'azure', name: '晴空蓝', color: Color(0xFF2563EB)),
  ThemeColorPreset(id: 'violet', name: '星云紫', color: Color(0xFF7C3AED)),
  ThemeColorPreset(id: 'coral', name: '落日橙', color: Color(0xFFF97316)),
  ThemeColorPreset(id: 'sakura', name: '樱花粉', color: Color(0xFFEC4899)),
  ThemeColorPreset(id: 'teal', name: '青瓷青', color: Color(0xFF0D9488)),
  ThemeColorPreset(id: 'amber', name: '琥珀金', color: Color(0xFFD97706)),
];

class AppearanceState {
  final ThemeMode themeMode;
  final String colorPresetId;
  final ColorSchemeStyle schemeStyle;
  final UiStylePreset uiStyle;
  final bool overrideSkinColors;
  final bool followCoverColor;
  final bool showLyricTranslation;
  final bool menuLyricsTranslation;
  final bool desktopLyricsEnabled;
  final DesktopLyricsMode desktopLyricsMode;
  final bool desktopLyricsLocked;
  final String lyricFont;
  final int lyricOutline;
  final String lyricColorPresetId;
  final int lyricPlayedStart;
  final int lyricPlayedEnd;
  final bool lyricPlayedGradient;
  final int lyricUnplayedStart;
  final int lyricUnplayedEnd;
  final bool lyricUnplayedGradient;
  final bool lyricGradientVertical;
  final double desktopLyricsFontSize;
  final int taskbarFontPercent;
  final bool taskbarStackedTranslation;
  final int floatingWidth;
  final int taskbarWidth;
  final int verticalHeight;
  final int verticalWidth;
  final int floatingHeight;
  final double verticalFont;
  double get activeFontSize => desktopLyricsMode == DesktopLyricsMode.vertical
      ? verticalFont
      : desktopLyricsFontSize;
  int get crossSize => desktopLyricsMode == DesktopLyricsMode.vertical
      ? verticalWidth
      : floatingHeight;
  int get lyricWidth => desktopLyricsMode == DesktopLyricsMode.vertical
      ? verticalHeight
      : desktopLyricsMode == DesktopLyricsMode.taskbar
      ? taskbarWidth
      : floatingWidth;
  final bool edgeCover;
  final bool appleNowPlaying;
  final bool showHotArtists;
  final BottomBarStyle bottomBarStyle;
  final LiquidGlassLevel liquidGlassLevel;
  final double liquidGlassTint;

  const AppearanceState({
    this.themeMode = ThemeMode.system,
    this.colorPresetId = 'emerald',
    this.schemeStyle = ColorSchemeStyle.expressive,
    this.uiStyle = UiStylePreset.expressive,
    this.overrideSkinColors = false,
    this.followCoverColor = false,
    this.showLyricTranslation = true,
    this.menuLyricsTranslation = true,
    this.desktopLyricsEnabled = false,
    this.desktopLyricsMode = DesktopLyricsMode.floating,
    this.desktopLyricsLocked = false,
    this.lyricFont = 'Microsoft YaHei UI',
    this.lyricOutline = 0xC80C0E14,
    this.lyricColorPresetId = kLyricColorFollowTheme,
    this.lyricPlayedStart = 0xFFEDE5FF,
    this.lyricPlayedEnd = 0xFF9B72FF,
    this.lyricPlayedGradient = true,
    this.lyricUnplayedStart = kDefaultLyricUnplayedArgb,
    this.lyricUnplayedEnd = 0xF5D9DFF2,
    this.lyricUnplayedGradient = false,
    this.lyricGradientVertical = true,
    this.desktopLyricsFontSize = 22.0,
    this.taskbarFontPercent = 40,
    this.taskbarStackedTranslation = false,
    this.floatingWidth = 0,
    this.verticalHeight = 0,
    this.verticalWidth = 0,
    this.floatingHeight = 0,
    this.verticalFont = 22,
    this.taskbarWidth = 0,
    this.edgeCover = true,
    this.appleNowPlaying = true,
    this.showHotArtists = false,
    this.bottomBarStyle = BottomBarStyle.floating,
    this.liquidGlassLevel = LiquidGlassLevel.standard,
    this.liquidGlassTint = 0.45,
  });

  ThemeColorPreset get colorPreset {
    final custom = parseColorCode(colorPresetId);
    if (custom != null) {
      return ThemeColorPreset(id: colorPresetId, name: '自定义', color: custom);
    }
    return kThemeColorPresets.firstWhere(
      (p) => p.id == colorPresetId,
      orElse: () => kThemeColorPresets.first,
    );
  }

  Color get seedColor => colorPreset.color;

  String get lyricColorPresetName {
    final preset = findLyricColorPreset(lyricColorPresetId);
    return preset?.name ?? '自定义';
  }

  ResolvedLyricColors resolveLyricColors(Color themeSeed) {
    if (lyricColorPresetId == kLyricColorFollowTheme) {
      return ResolvedLyricColors.fromThemeSeed(themeSeed);
    }
    return ResolvedLyricColors(
      playedStart: lyricPlayedStart,
      playedEnd: lyricPlayedGradient ? lyricPlayedEnd : lyricPlayedStart,
      unplayedStart: lyricUnplayedStart,
      unplayedEnd: lyricUnplayedGradient
          ? lyricUnplayedEnd
          : lyricUnplayedStart,
      gradientVertical: lyricGradientVertical,
      isFollowTheme: false,
    );
  }

  AppearanceState copyWith({
    ThemeMode? themeMode,
    String? colorPresetId,
    ColorSchemeStyle? schemeStyle,
    UiStylePreset? uiStyle,
    bool? overrideSkinColors,
    bool? followCoverColor,
    bool? showLyricTranslation,
    bool? menuLyricsTranslation,
    bool? desktopLyricsEnabled,
    DesktopLyricsMode? desktopLyricsMode,
    bool? desktopLyricsLocked,
    String? lyricFont,
    int? lyricOutline,
    String? lyricColorPresetId,
    int? lyricPlayedStart,
    int? lyricPlayedEnd,
    bool? lyricPlayedGradient,
    int? lyricUnplayedStart,
    int? lyricUnplayedEnd,
    bool? lyricUnplayedGradient,
    bool? lyricGradientVertical,
    double? desktopLyricsFontSize,
    int? taskbarFontPercent,
    bool? taskbarStackedTranslation,
    int? floatingWidth,
    int? verticalHeight,
    int? verticalWidth,
    int? floatingHeight,
    double? verticalFont,
    int? taskbarWidth,
    bool? edgeCover,
    bool? appleNowPlaying,
    bool? showHotArtists,
    BottomBarStyle? bottomBarStyle,
    LiquidGlassLevel? liquidGlassLevel,
    double? liquidGlassTint,
  }) {
    return AppearanceState(
      themeMode: themeMode ?? this.themeMode,
      colorPresetId: colorPresetId ?? this.colorPresetId,
      schemeStyle: schemeStyle ?? this.schemeStyle,
      uiStyle: uiStyle ?? this.uiStyle,
      overrideSkinColors: overrideSkinColors ?? this.overrideSkinColors,
      followCoverColor: followCoverColor ?? this.followCoverColor,
      menuLyricsTranslation: menuLyricsTranslation ?? this.menuLyricsTranslation,
      showLyricTranslation: showLyricTranslation ?? this.showLyricTranslation,
      desktopLyricsEnabled: desktopLyricsEnabled ?? this.desktopLyricsEnabled,
      desktopLyricsMode: desktopLyricsMode ?? this.desktopLyricsMode,
      lyricFont: lyricFont ?? this.lyricFont,
      lyricOutline: lyricOutline ?? this.lyricOutline,
      lyricColorPresetId: lyricColorPresetId ?? this.lyricColorPresetId,
      lyricPlayedStart: lyricPlayedStart ?? this.lyricPlayedStart,
      lyricPlayedEnd: lyricPlayedEnd ?? this.lyricPlayedEnd,
      lyricPlayedGradient: lyricPlayedGradient ?? this.lyricPlayedGradient,
      lyricUnplayedStart: lyricUnplayedStart ?? this.lyricUnplayedStart,
      lyricUnplayedEnd: lyricUnplayedEnd ?? this.lyricUnplayedEnd,
      lyricUnplayedGradient:
          lyricUnplayedGradient ?? this.lyricUnplayedGradient,
      lyricGradientVertical:
          lyricGradientVertical ?? this.lyricGradientVertical,
      desktopLyricsLocked: desktopLyricsLocked ?? this.desktopLyricsLocked,
      taskbarFontPercent: taskbarFontPercent ?? this.taskbarFontPercent,
      taskbarStackedTranslation:
          taskbarStackedTranslation ?? this.taskbarStackedTranslation,
      floatingWidth: floatingWidth ?? this.floatingWidth,
      verticalWidth: verticalWidth ?? this.verticalWidth,
      floatingHeight: floatingHeight ?? this.floatingHeight,
      verticalFont: verticalFont ?? this.verticalFont,
      verticalHeight: verticalHeight ?? this.verticalHeight,
      taskbarWidth: taskbarWidth ?? this.taskbarWidth,
      edgeCover: edgeCover ?? this.edgeCover,
      appleNowPlaying: appleNowPlaying ?? this.appleNowPlaying,
      showHotArtists: showHotArtists ?? this.showHotArtists,
      bottomBarStyle: bottomBarStyle ?? this.bottomBarStyle,
      liquidGlassLevel: liquidGlassLevel ?? this.liquidGlassLevel,
      liquidGlassTint: liquidGlassTint ?? this.liquidGlassTint,
      desktopLyricsFontSize:
          desktopLyricsFontSize ?? this.desktopLyricsFontSize,
    );
  }
}

class AppearanceNotifier extends Notifier<AppearanceState> {
  static const _kThemeMode = 'ui_theme_mode';
  static const _kColorPreset = 'ui_color_preset';
  static const _kOverride = 'ui_override_skin_colors';
  static const _kSchemeStyle = 'ui_scheme_style';
  static const _kUiStyle = 'ui_style_preset';
  static const _kFollowCover = 'ui_follow_cover_color';
  static const _kShowTrans = 'ui_show_lyric_translation';
  static const _kMenuTrans = 'menuLyricsTranslation';
  static const _kLyricFont = 'lyricFont';
  static const _kLyricOutline = 'lyricOutline';
  static const _kLyricColorPreset = 'ui_lyric_color_preset';
  static const _kLyricPlayedStart = 'ui_lyric_played_start';
  static const _kLyricPlayedEnd = 'ui_lyric_played_end';
  static const _kLyricPlayedGradient = 'ui_lyric_played_gradient';
  static const _kLyricUnplayedStart = 'ui_lyric_unplayed_start';
  static const _kLyricUnplayedEnd = 'ui_lyric_unplayed_end';
  static const _kLyricUnplayedGradient = 'ui_lyric_unplayed_gradient';
  static const _kLyricGradientVertical = 'ui_lyric_gradient_vertical';
  static const _kDesktopLyricsEnabled = 'ui_desktop_lyrics_enabled';
  static const _kDesktopLyricsMode = 'ui_desktop_lyrics_mode';
  static const _kDesktopLyricsLocked = 'ui_desktop_lyrics_locked';
  static const _kVerticalWidth = 'lyrics_vertical_width_px';
  static const _kFloatingHeight = 'lyrics_floating_height_px';
  static const _kVerticalFont = 'lyrics_vertical_font_size';
  static const _kVerticalHeight = 'lyrics_vertical_height';
  static const _kFloatingWidth = 'lyrics_floating_width';
  static const _kTaskbarWidth = 'lyrics_taskbar_width';
  static const _kTaskbarPercent = 'ui_taskbar_font_percent';
  static const _kTaskbarStackedTranslation = 'ui_taskbar_stacked_translation';
  static const _kEdgeCover = 'ui_player_edge_cover';
  static const _kAppleNowPlaying = 'ui_apple_now_playing';
  static const _kShowHotArtists = 'ui_show_hot_artists';
  static const _kBottomBarStyle = 'ui_bottom_bar_style';
  static const _kLiquidGlassLevel = 'ui_liquid_glass_level';
  static const _kLiquidGlassTint = 'ui_liquid_glass_tint';
  static const _kDesktopLyricsFontSize = 'ui_desktop_lyrics_font_size';

  static SharedPreferences? _cachedPrefs;

  static Future<void> ensureInitialized() async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
  }

  static AppearanceState loadInitialState() {
    final prefs = _cachedPrefs;
    if (prefs == null) return const AppearanceState();
    final modeStr = prefs.getString(_kThemeMode);
    final mode = switch (modeStr) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    return AppearanceState(
      themeMode: mode,
      colorPresetId: prefs.getString(_kColorPreset) ?? 'emerald',
      schemeStyle: ColorSchemeStyle.fromId(prefs.getString(_kSchemeStyle)),
      uiStyle: UiStylePreset.fromId(prefs.getString(_kUiStyle)),
      overrideSkinColors: prefs.getBool(_kOverride) ?? false,
      followCoverColor: prefs.getBool(_kFollowCover) ?? false,
      menuLyricsTranslation:
          prefs.getBool(_kMenuTrans) ?? prefs.getBool(_kShowTrans) ?? true,
      showLyricTranslation: prefs.getBool(_kShowTrans) ?? true,
      desktopLyricsEnabled: prefs.getBool(_kDesktopLyricsEnabled) ?? false,
      desktopLyricsMode: DesktopLyricsMode.fromId(
        prefs.getString(_kDesktopLyricsMode),
      ),
      lyricFont: prefs.getString(_kLyricFont) ?? 'Microsoft YaHei UI',
      lyricOutline: prefs.getInt(_kLyricOutline) ?? 0xC80C0E14,
      lyricColorPresetId:
          prefs.getString(_kLyricColorPreset) ?? kLyricColorFollowTheme,
      lyricPlayedStart: prefs.getInt(_kLyricPlayedStart) ?? 0xFFEDE5FF,
      lyricPlayedEnd: prefs.getInt(_kLyricPlayedEnd) ?? 0xFF9B72FF,
      lyricPlayedGradient: prefs.getBool(_kLyricPlayedGradient) ?? true,
      lyricUnplayedStart:
          prefs.getInt(_kLyricUnplayedStart) ?? kDefaultLyricUnplayedArgb,
      lyricUnplayedEnd: prefs.getInt(_kLyricUnplayedEnd) ?? 0xF5D9DFF2,
      lyricUnplayedGradient: prefs.getBool(_kLyricUnplayedGradient) ?? false,
      lyricGradientVertical: prefs.getBool(_kLyricGradientVertical) ?? true,
      desktopLyricsLocked: prefs.getBool(_kDesktopLyricsLocked) ?? false,
      verticalWidth: (prefs.getInt(_kVerticalWidth) ?? 0).clamp(0, 360),
      floatingHeight: (prefs.getInt(_kFloatingHeight) ?? 0).clamp(0, 360),
      verticalFont:
          (prefs.getDouble(_kVerticalFont) ??
                  prefs.getDouble(_kDesktopLyricsFontSize) ??
                  22.0)
              .clamp(14.0, 60.0),
      verticalHeight: (prefs.getInt(_kVerticalHeight) ?? 0).clamp(0, 100),
      floatingWidth: (prefs.getInt(_kFloatingWidth) ?? 0).clamp(0, 100),
      taskbarWidth: (prefs.getInt(_kTaskbarWidth) ?? 0).clamp(0, 100),
      taskbarFontPercent: (prefs.getInt(_kTaskbarPercent) ?? 40).clamp(30, 60),
      taskbarStackedTranslation:
          prefs.getBool(_kTaskbarStackedTranslation) ?? false,
      edgeCover: prefs.getBool(_kEdgeCover) ?? true,
      appleNowPlaying: prefs.getBool(_kAppleNowPlaying) ?? true,
      showHotArtists: prefs.getBool(_kShowHotArtists) ?? false,
      bottomBarStyle: BottomBarStyle.fromId(prefs.getString(_kBottomBarStyle)),
      liquidGlassLevel: LiquidGlassLevel.fromId(
        prefs.getString(_kLiquidGlassLevel),
      ),
      liquidGlassTint: (prefs.getDouble(_kLiquidGlassTint) ?? 0.45).clamp(
        0.0,
        1.0,
      ),
      desktopLyricsFontSize: (prefs.getDouble(_kDesktopLyricsFontSize) ?? 22.0)
          .clamp(14.0, 60.0),
    );
  }

  @override
  AppearanceState build() {
    return loadInitialState();
  }

  Future<SharedPreferences> _prefs() async {
    return _cachedPrefs ??= await SharedPreferences.getInstance();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    final p = await _prefs();
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await p.setString(_kThemeMode, value);
  }

  Future<void> toggleDarkLight(Brightness currentBrightness) async {
    final next = currentBrightness == Brightness.dark
        ? ThemeMode.light
        : ThemeMode.dark;
    await setThemeMode(next);
  }

  Future<void> setCustomColor(Color color) => setColorPreset(colorCode(color));

  Future<void> setColorPreset(String id) async {
    final style = state.schemeStyle == ColorSchemeStyle.monochrome
        ? ColorSchemeStyle.tonalSpot
        : state.schemeStyle;
    state = state.copyWith(
      colorPresetId: id,
      overrideSkinColors: true,
      followCoverColor: false,
      schemeStyle: style,
    );
    final p = await _prefs();
    await Future.wait([
      p.setString(_kColorPreset, id),
      p.setBool(_kOverride, true),
      p.setBool(_kFollowCover, false),
      p.setString(_kSchemeStyle, style.id),
    ]);
  }

  Future<void> restoreSkinColors() async {
    if (!state.overrideSkinColors && !state.followCoverColor) return;
    state = state.copyWith(overrideSkinColors: false, followCoverColor: false);
    final prefs = await _prefs();
    await Future.wait([
      prefs.setBool(_kOverride, false),
      prefs.setBool(_kFollowCover, false),
    ]);
  }

  Future<void> setSchemeStyle(ColorSchemeStyle style) async {
    state = state.copyWith(schemeStyle: style);
    final p = await _prefs();
    await p.setString(_kSchemeStyle, style.id);
  }

  Future<void> setUiStyle(UiStylePreset style) async {
    state = state.copyWith(uiStyle: style);
    final p = await _prefs();
    await p.setString(_kUiStyle, style.id);
  }

  Future<void> setBottomBarStyle(BottomBarStyle style) async {
    state = state.copyWith(bottomBarStyle: style);
    final p = await _prefs();
    await p.setString(_kBottomBarStyle, style.id);
  }

  Future<void> setLiquidGlassLevel(LiquidGlassLevel level) async {
    state = state.copyWith(liquidGlassLevel: level);
    final p = await _prefs();
    await p.setString(_kLiquidGlassLevel, level.id);
  }

  Future<void> setLiquidGlassTint(double value, {bool persist = true}) async {
    final clamped = value.clamp(0.0, 1.0).toDouble();
    final wakeGlass = state.liquidGlassLevel == LiquidGlassLevel.off;
    final nextLevel = wakeGlass
        ? LiquidGlassLevel.standard
        : state.liquidGlassLevel;
    state = state.copyWith(
      liquidGlassTint: clamped,
      liquidGlassLevel: wakeGlass ? nextLevel : null,
    );
    if (!persist) return;
    final p = await _prefs();
    await Future.wait([
      p.setDouble(_kLiquidGlassTint, clamped),
      p.setString(_kLiquidGlassLevel, nextLevel.id),
    ]);
  }

  Future<void> setFollowCoverColor(bool follow) async {
    state = state.copyWith(followCoverColor: follow);
    final p = await _prefs();
    await p.setBool(_kFollowCover, follow);
  }

  Future<void> setMenuLyricsTranslation(bool show) async {
    state = state.copyWith(menuLyricsTranslation: show);
    await (await _prefs()).setBool(_kMenuTrans, show);
  }

  Future<void> setShowLyricTranslation(bool show) async {
    final menu = state.menuLyricsTranslation;
    state = state.copyWith(showLyricTranslation: show);
    final p = await _prefs();
    if (!p.containsKey(_kMenuTrans)) {
      await p.setBool(_kMenuTrans, menu);
    }
    await p.setBool(_kShowTrans, show);
  }

  Future<void> setDesktopLyricsEnabled(bool enabled) async {
    state = state.copyWith(desktopLyricsEnabled: enabled);
    final p = await _prefs();
    await p.setBool(_kDesktopLyricsEnabled, enabled);
  }

  Future<void> setDesktopLyricsMode(DesktopLyricsMode mode) async {
    state = state.copyWith(desktopLyricsMode: mode);
    final p = await _prefs();
    await p.setString(_kDesktopLyricsMode, mode.id);
  }

  Future<void> setDesktopLyricsLocked(bool locked) async {
    state = state.copyWith(desktopLyricsLocked: locked);
    final p = await _prefs();
    await p.setBool(_kDesktopLyricsLocked, locked);
  }

  Future<void> setLyricStyle({String? font, int? outline}) async {
    state = state.copyWith(lyricFont: font, lyricOutline: outline);
    final p = await _prefs();
    if (font != null) await p.setString(_kLyricFont, font);
    if (outline != null) await p.setInt(_kLyricOutline, outline);
  }

  Future<void> setLyricColorPreset(String presetId) async {
    final preset = findLyricColorPreset(presetId);
    if (preset == null) return;
    if (preset.isFollowTheme) {
      state = state.copyWith(lyricColorPresetId: kLyricColorFollowTheme);
      final p = await _prefs();
      await p.setString(_kLyricColorPreset, kLyricColorFollowTheme);
      return;
    }
    state = state.copyWith(
      lyricColorPresetId: preset.id,
      lyricPlayedStart: preset.playedStart,
      lyricPlayedEnd: preset.playedEnd,
      lyricPlayedGradient: preset.playedGradient,
      lyricUnplayedStart: preset.unplayedStart,
      lyricUnplayedEnd: preset.unplayedEnd,
      lyricUnplayedGradient: preset.unplayedGradient,
      lyricGradientVertical: preset.gradientVertical,
    );
    final p = await _prefs();
    await Future.wait([
      p.setString(_kLyricColorPreset, preset.id),
      p.setInt(_kLyricPlayedStart, preset.playedStart),
      p.setInt(_kLyricPlayedEnd, preset.playedEnd),
      p.setBool(_kLyricPlayedGradient, preset.playedGradient),
      p.setInt(_kLyricUnplayedStart, preset.unplayedStart),
      p.setInt(_kLyricUnplayedEnd, preset.unplayedEnd),
      p.setBool(_kLyricUnplayedGradient, preset.unplayedGradient),
      p.setBool(_kLyricGradientVertical, preset.gradientVertical),
    ]);
  }

  Future<void> setLyricCustomColors({
    Color? themeSeedSnapshot,
    int? playedStart,
    int? playedEnd,
    bool? playedGradient,
    int? unplayedStart,
    int? unplayedEnd,
    bool? unplayedGradient,
    bool? gradientVertical,
  }) async {
    // When detaching from follow_theme, snapshot the currently resolved colors
    // so editing one side preserves the other side cleanly.
    final base = state.lyricColorPresetId == kLyricColorFollowTheme
        ? state.resolveLyricColors(themeSeedSnapshot ?? state.seedColor)
        : null;
    final nextPlayedStart =
        playedStart ?? base?.playedStart ?? state.lyricPlayedStart;
    final nextPlayedEnd = playedEnd ?? base?.playedEnd ?? state.lyricPlayedEnd;
    final nextPlayedGrad =
        playedGradient ??
        (base != null ? base.hasPlayedGradient : state.lyricPlayedGradient);
    final nextUnplayedStart =
        unplayedStart ?? base?.unplayedStart ?? state.lyricUnplayedStart;
    final nextUnplayedEnd =
        unplayedEnd ?? base?.unplayedEnd ?? state.lyricUnplayedEnd;
    final nextUnplayedGrad =
        unplayedGradient ??
        (base != null ? base.hasUnplayedGradient : state.lyricUnplayedGradient);
    final nextVertical =
        gradientVertical ??
        base?.gradientVertical ??
        state.lyricGradientVertical;

    state = state.copyWith(
      lyricColorPresetId: kLyricColorCustom,
      lyricPlayedStart: nextPlayedStart,
      lyricPlayedEnd: nextPlayedEnd,
      lyricPlayedGradient: nextPlayedGrad,
      lyricUnplayedStart: nextUnplayedStart,
      lyricUnplayedEnd: nextUnplayedEnd,
      lyricUnplayedGradient: nextUnplayedGrad,
      lyricGradientVertical: nextVertical,
    );
    final p = await _prefs();
    await Future.wait([
      p.setString(_kLyricColorPreset, kLyricColorCustom),
      p.setInt(_kLyricPlayedStart, nextPlayedStart),
      p.setInt(_kLyricPlayedEnd, nextPlayedEnd),
      p.setBool(_kLyricPlayedGradient, nextPlayedGrad),
      p.setInt(_kLyricUnplayedStart, nextUnplayedStart),
      p.setInt(_kLyricUnplayedEnd, nextUnplayedEnd),
      p.setBool(_kLyricUnplayedGradient, nextUnplayedGrad),
      p.setBool(_kLyricGradientVertical, nextVertical),
    ]);
  }

  Future<void> setLyricWidth(int value) async {
    final embedded = state.desktopLyricsMode == DesktopLyricsMode.taskbar;
    final width = value == 0 ? 0 : value.clamp(10, 100);
    final vertical = state.desktopLyricsMode == DesktopLyricsMode.vertical;
    state = vertical
        ? state.copyWith(verticalHeight: width)
        : embedded
        ? state.copyWith(taskbarWidth: width)
        : state.copyWith(floatingWidth: width);
    final prefs = await _prefs();
    await prefs.setInt(
      vertical
          ? _kVerticalHeight
          : embedded
          ? _kTaskbarWidth
          : _kFloatingWidth,
      width,
    );
  }

  Future<void> setTaskbarFontPercent(int value) async {
    final percent = value.clamp(30, 60);
    state = state.copyWith(taskbarFontPercent: percent);
    final p = await _prefs();
    await p.setInt(_kTaskbarPercent, percent);
  }

  Future<void> setTaskbarStackedTranslation(bool stacked) async {
    state = state.copyWith(taskbarStackedTranslation: stacked);
    final p = await _prefs();
    await p.setBool(_kTaskbarStackedTranslation, stacked);
  }

  Future<void> setEdgeCover(bool enabled) async {
    state = state.copyWith(edgeCover: enabled);
    final prefs = await _prefs();
    await prefs.setBool(_kEdgeCover, enabled);
  }

  Future<void> setAppleNowPlaying(bool enabled) async {
    state = state.copyWith(appleNowPlaying: enabled);
    final prefs = await _prefs();
    await prefs.setBool(_kAppleNowPlaying, enabled);
  }

  Future<void> setShowHotArtists(bool enabled) async {
    state = state.copyWith(showHotArtists: enabled);
    final prefs = await _prefs();
    await prefs.setBool(_kShowHotArtists, enabled);
  }

  Future<void> setCrossSize(int size) async {
    final vertical = state.desktopLyricsMode == DesktopLyricsMode.vertical;
    final value = size == 0 ? 0 : size.clamp(64, 360);
    state = vertical
        ? state.copyWith(verticalWidth: value)
        : state.copyWith(floatingHeight: value);
    await (await _prefs()).setInt(
      vertical ? _kVerticalWidth : _kFloatingHeight,
      value,
    );
  }

  Future<void> setDesktopLyricsFontSize(double size) async {
    final clamped = size.clamp(14.0, 60.0);
    if (state.desktopLyricsMode == DesktopLyricsMode.vertical) {
      state = state.copyWith(verticalFont: clamped);
      await (await _prefs()).setDouble(_kVerticalFont, clamped);
      return;
    }
    final previousVertical = state.verticalFont;
    state = state.copyWith(desktopLyricsFontSize: clamped);
    final p = await _prefs();
    if (!p.containsKey(_kVerticalFont)) {
      await p.setDouble(_kVerticalFont, previousVertical);
    }
    await p.setDouble(_kDesktopLyricsFontSize, clamped);
  }
}

final appearanceProvider =
    NotifierProvider<AppearanceNotifier, AppearanceState>(
      AppearanceNotifier.new,
    );
