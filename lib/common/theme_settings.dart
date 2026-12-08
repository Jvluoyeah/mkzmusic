import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  expressive('expressive', '灵动圆润', 'MD3E 大圆角与柔和色调层次', 26, 20, false),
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
  final bool followCoverColor;

  const AppearanceState({
    this.themeMode = ThemeMode.system,
    this.colorPresetId = 'emerald',
    this.schemeStyle = ColorSchemeStyle.expressive,
    this.uiStyle = UiStylePreset.expressive,
    this.followCoverColor = false,
  });

  ThemeColorPreset get colorPreset => kThemeColorPresets.firstWhere(
        (p) => p.id == colorPresetId,
        orElse: () => kThemeColorPresets.first,
      );

  Color get seedColor => colorPreset.color;

  AppearanceState copyWith({
    ThemeMode? themeMode,
    String? colorPresetId,
    ColorSchemeStyle? schemeStyle,
    UiStylePreset? uiStyle,
    bool? followCoverColor,
  }) {
    return AppearanceState(
      themeMode: themeMode ?? this.themeMode,
      colorPresetId: colorPresetId ?? this.colorPresetId,
      schemeStyle: schemeStyle ?? this.schemeStyle,
      uiStyle: uiStyle ?? this.uiStyle,
      followCoverColor: followCoverColor ?? this.followCoverColor,
    );
  }
}

class AppearanceNotifier extends Notifier<AppearanceState> {
  static const _kThemeMode = 'ui_theme_mode';
  static const _kColorPreset = 'ui_color_preset';
  static const _kSchemeStyle = 'ui_scheme_style';
  static const _kUiStyle = 'ui_style_preset';
  static const _kFollowCover = 'ui_follow_cover_color';

  @override
  AppearanceState build() {
    _loadFromPrefs();
    return const AppearanceState();
  }

  Future<void> _loadFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final modeStr = prefs.getString(_kThemeMode);
    final mode = switch (modeStr) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    state = AppearanceState(
      themeMode: mode,
      colorPresetId: prefs.getString(_kColorPreset) ?? 'emerald',
      schemeStyle: ColorSchemeStyle.fromId(prefs.getString(_kSchemeStyle)),
      uiStyle: UiStylePreset.fromId(prefs.getString(_kUiStyle)),
      followCoverColor: prefs.getBool(_kFollowCover) ?? false,
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    final prefs = await SharedPreferences.getInstance();
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await prefs.setString(_kThemeMode, value);
  }

  Future<void> toggleDarkLight(Brightness currentBrightness) async {
    final next =
        currentBrightness == Brightness.dark ? ThemeMode.light : ThemeMode.dark;
    await setThemeMode(next);
  }

  Future<void> setColorPreset(String id) async {
    state = state.copyWith(colorPresetId: id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kColorPreset, id);
  }

  Future<void> setSchemeStyle(ColorSchemeStyle style) async {
    state = state.copyWith(schemeStyle: style);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSchemeStyle, style.id);
  }

  Future<void> setUiStyle(UiStylePreset style) async {
    state = state.copyWith(uiStyle: style);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kUiStyle, style.id);
  }

  Future<void> setFollowCoverColor(bool follow) async {
    state = state.copyWith(followCoverColor: follow);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kFollowCover, follow);
  }
}

final appearanceProvider =
    NotifierProvider<AppearanceNotifier, AppearanceState>(
  AppearanceNotifier.new,
);
