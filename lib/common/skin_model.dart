import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:path/path.dart' as p;

/// Current skin manifest schema version supported by the player.
const int kSkinSchemaVersion = 1;

/// Built-in default skin ID that delegates styling to user's appearance controls.
const String kDefaultSkinId = 'default';

final RegExp _kSkinIdPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{1,47}$');

/// Parses `#RGB`, `#RRGGBB`, `#AARRGGBB`, `0xRRGGBB`, or `0xAARRGGBB`.
Color? parseSkinColor(Object? raw) {
  if (raw is! String) return null;
  var hex = raw.trim().replaceFirst(RegExp(r'^(#|0[xX])'), '');
  if (hex.length == 3) {
    hex = hex.split('').map((c) => c + c).join();
  }
  if (hex.length == 6 && RegExp(r'^[a-fA-F0-9]{6}$').hasMatch(hex)) {
    return Color(0xFF000000 | int.parse(hex, radix: 16));
  }
  if (hex.length == 8 && RegExp(r'^[a-fA-F0-9]{8}$').hasMatch(hex)) {
    return Color(int.parse(hex, radix: 16));
  }
  return null;
}

/// Formats a [Color] as `#RRGGBB` (or `#AARRGGBB` when translucent).
String formatSkinColor(Color color) {
  final argb = color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase();
  if (argb.startsWith('FF')) {
    return '#${argb.substring(2)}';
  }
  return '#$argb';
}

/// Validates that a relative asset path inside a skin folder cannot escape it.
bool isSafeSkinRelativePath(String rawPath) {
  final trimmed = rawPath.trim();
  if (trimmed.isEmpty) return false;
  if (trimmed.startsWith('/') || trimmed.startsWith('\\')) return false;
  if (trimmed.contains(':') || trimmed.contains('\u0000')) return false;
  final segments = trimmed.split(RegExp(r'[/\\]'));
  for (final segment in segments) {
    if (segment.isEmpty || segment == '.' || segment == '..') {
      return false;
    }
  }
  return true;
}

class SkinColorOverrides {
  final Color? primary;
  final Color? onPrimary;
  final Color? secondary;
  final Color? surface;
  final Color? surfaceContainer;
  final Color? surfaceContainerHigh;
  final Color? onSurface;
  final Color? onSurfaceVariant;
  final Color? outline;

  const SkinColorOverrides({
    this.primary,
    this.onPrimary,
    this.secondary,
    this.surface,
    this.surfaceContainer,
    this.surfaceContainerHigh,
    this.onSurface,
    this.onSurfaceVariant,
    this.outline,
  });

  bool get isEmpty =>
      primary == null &&
      onPrimary == null &&
      secondary == null &&
      surface == null &&
      surfaceContainer == null &&
      surfaceContainerHigh == null &&
      onSurface == null &&
      onSurfaceVariant == null &&
      outline == null;

  ColorScheme applyTo(ColorScheme base) {
    if (isEmpty) return base;
    return base.copyWith(
      primary: primary,
      onPrimary: onPrimary,
      secondary: secondary,
      surface: surface,
      surfaceContainerLow: surfaceContainer,
      surfaceContainer: surfaceContainer,
      surfaceContainerHigh: surfaceContainerHigh ?? surfaceContainer,
      onSurface: onSurface,
      onSurfaceVariant: onSurfaceVariant,
      outlineVariant: outline,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    void put(String key, Color? value) {
      if (value != null) map[key] = formatSkinColor(value);
    }

    put('primary', primary);
    put('onPrimary', onPrimary);
    put('secondary', secondary);
    put('surface', surface);
    put('surfaceContainer', surfaceContainer);
    put('surfaceContainerHigh', surfaceContainerHigh);
    put('onSurface', onSurface);
    put('onSurfaceVariant', onSurfaceVariant);
    put('outline', outline);
    return map;
  }

  static SkinColorOverrides parse(
    Object? raw,
    String prefix,
    List<String> errors,
  ) {
    if (raw == null) return const SkinColorOverrides();
    if (raw is! Map) {
      errors.add('$prefix 必须是对象');
      return const SkinColorOverrides();
    }
    Color? readColor(String key) {
      final value = raw[key];
      if (value == null) return null;
      final parsed = parseSkinColor(value);
      if (parsed == null) {
        errors.add('$prefix.$key 颜色格式无效（请使用 #RRGGBB 或 #AARRGGBB）');
      }
      return parsed;
    }

    return SkinColorOverrides(
      primary: readColor('primary'),
      onPrimary: readColor('onPrimary'),
      secondary: readColor('secondary'),
      surface: readColor('surface'),
      surfaceContainer: readColor('surfaceContainer'),
      surfaceContainerHigh: readColor('surfaceContainerHigh'),
      onSurface: readColor('onSurface'),
      onSurfaceVariant: readColor('onSurfaceVariant'),
      outline: readColor('outline'),
    );
  }
}

class SkinPalette {
  final Color? seed;
  final ColorSchemeStyle? scheme;
  final SkinColorOverrides light;
  final SkinColorOverrides dark;

  const SkinPalette({
    this.seed,
    this.scheme,
    this.light = const SkinColorOverrides(),
    this.dark = const SkinColorOverrides(),
  });

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (seed != null) map['seed'] = formatSkinColor(seed!);
    if (scheme != null) map['scheme'] = scheme!.id;
    if (!light.isEmpty) map['light'] = light.toJson();
    if (!dark.isEmpty) map['dark'] = dark.toJson();
    return map;
  }
}

enum SkinButtonStyle {
  pill('pill'),
  rounded('rounded');

  final String id;
  const SkinButtonStyle(this.id);

  static SkinButtonStyle? fromId(Object? raw) {
    if (raw == null) return null;
    for (final v in values) {
      if (v.id == raw) return v;
    }
    return null;
  }
}

class SkinShape {
  final double? cardRadius;
  final double? itemRadius;
  final SkinButtonStyle? buttonStyle;
  final double? buttonRadius;
  final double? borderWidth;
  final bool? showBorder;

  const SkinShape({
    this.cardRadius,
    this.itemRadius,
    this.buttonStyle,
    this.buttonRadius,
    this.borderWidth,
    this.showBorder,
  });

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (cardRadius != null) map['cardRadius'] = cardRadius;
    if (itemRadius != null) map['itemRadius'] = itemRadius;
    if (buttonStyle != null) map['buttonStyle'] = buttonStyle!.id;
    if (buttonRadius != null) map['buttonRadius'] = buttonRadius;
    if (borderWidth != null) map['borderWidth'] = borderWidth;
    if (showBorder != null) map['showBorder'] = showBorder;
    return map;
  }
}

class SkinSurface {
  final String? backgroundImage;
  final BoxFit backgroundFit;
  final double backgroundOpacity;
  final double backgroundBlur;
  final double cardOpacity;
  final Color? overlayScrim;
  final double overlayOpacity;

  const SkinSurface({
    this.backgroundImage,
    this.backgroundFit = BoxFit.cover,
    this.backgroundOpacity = 0.24,
    this.backgroundBlur = 0,
    this.cardOpacity = 1.0,
    this.overlayScrim,
    this.overlayOpacity = 0.0,
  });

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'backgroundFit': _boxFitToId(backgroundFit),
      'backgroundOpacity': backgroundOpacity,
      'backgroundBlur': backgroundBlur,
      'cardOpacity': cardOpacity,
      'overlayOpacity': overlayOpacity,
    };
    if (backgroundImage != null) map['backgroundImage'] = backgroundImage;
    if (overlayScrim != null) {
      map['overlayScrim'] = formatSkinColor(overlayScrim!);
    }
    return map;
  }

  static String _boxFitToId(BoxFit fit) => switch (fit) {
    BoxFit.contain => 'contain',
    BoxFit.fill => 'fill',
    BoxFit.fitWidth => 'fitWidth',
    BoxFit.fitHeight => 'fitHeight',
    _ => 'cover',
  };

  static BoxFit boxFitFromId(Object? raw) => switch (raw) {
    'contain' => BoxFit.contain,
    'fill' => BoxFit.fill,
    'fitWidth' => BoxFit.fitWidth,
    'fitHeight' => BoxFit.fitHeight,
    _ => BoxFit.cover,
  };
}

class SkinTypography {
  final String? fontFamily;
  final FontWeight? titleWeight;

  const SkinTypography({this.fontFamily, this.titleWeight});

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (fontFamily != null) map['fontFamily'] = fontFamily;
    if (titleWeight != null) map['titleWeight'] = titleWeight!.value;
    return map;
  }
}

class SkinLyricsStyle {
  final Color? activeColor;
  final Color? inactiveColor;
  final Color? outlineColor;

  const SkinLyricsStyle({
    this.activeColor,
    this.inactiveColor,
    this.outlineColor,
  });

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (activeColor != null) map['activeColor'] = formatSkinColor(activeColor!);
    if (inactiveColor != null) {
      map['inactiveColor'] = formatSkinColor(inactiveColor!);
    }
    if (outlineColor != null) {
      map['outlineColor'] = formatSkinColor(outlineColor!);
    }
    return map;
  }
}

/// Complete declarative skin package loaded at runtime.
class PlayerSkin {
  final int schemaVersion;
  final String id;
  final String name;
  final String version;
  final String author;
  final String description;
  final ThemeMode? preferredMode;
  final SkinPalette palette;
  final SkinShape shape;
  final SkinSurface surface;
  final SkinTypography typography;
  final SkinLyricsStyle lyrics;
  final bool builtIn;
  final String? directoryPath;

  const PlayerSkin({
    this.schemaVersion = kSkinSchemaVersion,
    required this.id,
    required this.name,
    this.version = '1.0.0',
    this.author = 'Mikazsuki',
    this.description = '',
    this.preferredMode,
    this.palette = const SkinPalette(),
    this.shape = const SkinShape(),
    this.surface = const SkinSurface(),
    this.typography = const SkinTypography(),
    this.lyrics = const SkinLyricsStyle(),
    this.builtIn = false,
    this.directoryPath,
  });

  bool get isDefault => id == kDefaultSkinId;

  /// Resolves the background image file on disk if configured and safe.
  File? resolveBackgroundFile() {
    final rel = surface.backgroundImage;
    final dir = directoryPath;
    if (rel == null || dir == null || !isSafeSkinRelativePath(rel)) {
      return null;
    }
    final resolved = File(p.join(dir, rel));
    return resolved.existsSync() ? resolved : null;
  }

  /// Representative preview colors for skin cards in Settings.
  List<Color> previewSwatches(Brightness brightness) {
    final overrides = brightness == Brightness.dark
        ? palette.dark
        : palette.light;
    final primary =
        overrides.primary ?? palette.seed ?? const Color(0xFF1ED760);
    final surfaceColor =
        overrides.surface ??
        (brightness == Brightness.dark
            ? const Color(0xFF161618)
            : const Color(0xFFF8F9FA));
    final secondary =
        overrides.secondary ??
        overrides.surfaceContainer ??
        Color.lerp(primary, surfaceColor, 0.55)!;
    return [primary, secondary, surfaceColor];
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'schemaVersion': schemaVersion,
      'id': id,
      'name': name,
      'version': version,
      'author': author,
      if (description.isNotEmpty) 'description': description,
      if (preferredMode != null)
        'mode': switch (preferredMode!) {
          ThemeMode.light => 'light',
          ThemeMode.dark => 'dark',
          ThemeMode.system => 'system',
        },
      'palette': palette.toJson(),
      'shape': shape.toJson(),
      'surface': surface.toJson(),
    };
    final typoJson = typography.toJson();
    if (typoJson.isNotEmpty) map['typography'] = typoJson;
    final lyricsJson = lyrics.toJson();
    if (lyricsJson.isNotEmpty) map['lyrics'] = lyricsJson;
    return map;
  }

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}

class SkinParseResult {
  final PlayerSkin? skin;
  final List<String> errors;

  const SkinParseResult({this.skin, this.errors = const []});

  bool get isValid => skin != null && errors.isEmpty;
}

/// Validates and parses a skin manifest map into a [PlayerSkin].
SkinParseResult parseSkinManifest(
  Map<String, dynamic> map, {
  bool builtIn = false,
  String? directoryPath,
}) {
  final errors = <String>[];

  final schemaRaw = map['schemaVersion'];
  if (schemaRaw is! int || schemaRaw != kSkinSchemaVersion) {
    errors.add('不支持的皮肤规范版本，仅支持 schemaVersion = $kSkinSchemaVersion');
  }

  final idRaw = map['id'];
  final id = idRaw is String ? idRaw.trim() : '';
  if (id.isEmpty) {
    errors.add('缺少皮肤标识 (id)');
  } else if (!builtIn && id == kDefaultSkinId) {
    errors.add('皮肤标识不能使用保留名称 default');
  } else if (!_kSkinIdPattern.hasMatch(id)) {
    errors.add('皮肤标识仅支持小写字母、数字、连字符或下划线（2-48 位）');
  }

  final nameRaw = map['name'];
  final name = nameRaw is String ? nameRaw.trim() : '';
  if (name.isEmpty) {
    errors.add('缺少皮肤名称 (name)');
  }

  final version = (map['version'] is String && (map['version'] as String).trim().isNotEmpty)
      ? (map['version'] as String).trim()
      : '1.0.0';
  final author = (map['author'] is String && (map['author'] as String).trim().isNotEmpty)
      ? (map['author'] as String).trim()
      : '匿名作者';
  final description = map['description'] is String
      ? (map['description'] as String).trim()
      : '';

  ThemeMode? preferredMode;
  final modeRaw = map['mode'];
  if (modeRaw != null) {
    switch (modeRaw) {
      case 'light':
        preferredMode = ThemeMode.light;
        break;
      case 'dark':
        preferredMode = ThemeMode.dark;
        break;
      case 'system':
        preferredMode = ThemeMode.system;
        break;
      default:
        errors.add('明暗模式 mode 仅支持 light、dark 或 system');
    }
  }

  // Palette
  SkinPalette palette = const SkinPalette();
  final paletteRaw = map['palette'];
  if (paletteRaw != null) {
    if (paletteRaw is! Map) {
      errors.add('palette 必须是对象');
    } else {
      Color? seed;
      if (paletteRaw['seed'] != null) {
        seed = parseSkinColor(paletteRaw['seed']);
        if (seed == null) {
          errors.add('palette.seed 颜色格式无效');
        }
      }
      ColorSchemeStyle? scheme;
      if (paletteRaw['scheme'] != null) {
        final rawScheme = paletteRaw['scheme'];
        final match = ColorSchemeStyle.values.where((s) => s.id == rawScheme);
        if (match.isEmpty) {
          errors.add('palette.scheme 不支持该配色方案');
        } else {
          scheme = match.first;
        }
      }
      final light = SkinColorOverrides.parse(
        paletteRaw['light'],
        'palette.light',
        errors,
      );
      final dark = SkinColorOverrides.parse(
        paletteRaw['dark'],
        'palette.dark',
        errors,
      );
      palette = SkinPalette(
        seed: seed,
        scheme: scheme,
        light: light,
        dark: dark,
      );
    }
  }

  // Shape
  double? readDouble(
    Map src,
    String key,
    double min,
    double max,
    String prefix,
  ) {
    final v = src[key];
    if (v == null) return null;
    if (v is! num) {
      errors.add('$prefix.$key 必须是数字');
      return null;
    }
    return v.toDouble().clamp(min, max);
  }

  SkinShape shape = const SkinShape();
  final shapeRaw = map['shape'];
  if (shapeRaw != null) {
    if (shapeRaw is! Map) {
      errors.add('shape 必须是对象');
    } else {
      SkinButtonStyle? buttonStyle;
      if (shapeRaw['buttonStyle'] != null) {
        buttonStyle = SkinButtonStyle.fromId(shapeRaw['buttonStyle']);
        if (buttonStyle == null) {
          errors.add('shape.buttonStyle 仅支持 pill 或 rounded');
        }
      }
      bool? showBorder;
      if (shapeRaw['showBorder'] != null) {
        if (shapeRaw['showBorder'] is bool) {
          showBorder = shapeRaw['showBorder'] as bool;
        } else {
          errors.add('shape.showBorder 必须是布尔值');
        }
      }
      shape = SkinShape(
        cardRadius: readDouble(shapeRaw, 'cardRadius', 0, 40, 'shape'),
        itemRadius: readDouble(shapeRaw, 'itemRadius', 0, 32, 'shape'),
        buttonStyle: buttonStyle,
        buttonRadius: readDouble(shapeRaw, 'buttonRadius', 0, 32, 'shape'),
        borderWidth: readDouble(shapeRaw, 'borderWidth', 0, 3, 'shape'),
        showBorder: showBorder,
      );
    }
  }

  // Surface
  SkinSurface surface = const SkinSurface();
  final surfaceRaw = map['surface'];
  if (surfaceRaw != null) {
    if (surfaceRaw is! Map) {
      errors.add('surface 必须是对象');
    } else {
      String? bgImage;
      if (surfaceRaw['backgroundImage'] != null) {
        if (surfaceRaw['backgroundImage'] is! String ||
            !isSafeSkinRelativePath(surfaceRaw['backgroundImage'] as String)) {
          errors.add('surface.backgroundImage 必须是皮肤目录内的安全相对路径');
        } else {
          bgImage = (surfaceRaw['backgroundImage'] as String).trim();
        }
      }
      Color? scrim;
      if (surfaceRaw['overlayScrim'] != null) {
        scrim = parseSkinColor(surfaceRaw['overlayScrim']);
        if (scrim == null) {
          errors.add('surface.overlayScrim 颜色格式无效');
        }
      }
      surface = SkinSurface(
        backgroundImage: bgImage,
        backgroundFit: SkinSurface.boxFitFromId(surfaceRaw['backgroundFit']),
        backgroundOpacity:
            readDouble(surfaceRaw, 'backgroundOpacity', 0, 1, 'surface') ??
            0.24,
        backgroundBlur:
            readDouble(surfaceRaw, 'backgroundBlur', 0, 40, 'surface') ?? 0,
        cardOpacity:
            readDouble(surfaceRaw, 'cardOpacity', 0.25, 1, 'surface') ?? 1.0,
        overlayScrim: scrim,
        overlayOpacity:
            readDouble(surfaceRaw, 'overlayOpacity', 0, 0.85, 'surface') ?? 0.0,
      );
    }
  }

  // Typography
  SkinTypography typography = const SkinTypography();
  final typoRaw = map['typography'];
  if (typoRaw != null) {
    if (typoRaw is! Map) {
      errors.add('typography 必须是对象');
    } else {
      final font = typoRaw['fontFamily'] is String &&
              (typoRaw['fontFamily'] as String).trim().isNotEmpty
          ? (typoRaw['fontFamily'] as String).trim()
          : null;
      FontWeight? weight;
      final wRaw = typoRaw['titleWeight'];
      if (wRaw != null) {
        if (wRaw is int) {
          weight = FontWeight.values.firstWhere(
            (w) => w.value == wRaw,
            orElse: () => FontWeight.w700,
          );
        } else {
          errors.add('typography.titleWeight 必须是字重整数（如 600、700、800）');
        }
      }
      typography = SkinTypography(fontFamily: font, titleWeight: weight);
    }
  }

  // Lyrics
  SkinLyricsStyle lyrics = const SkinLyricsStyle();
  final lyricsRaw = map['lyrics'];
  if (lyricsRaw != null) {
    if (lyricsRaw is! Map) {
      errors.add('lyrics 必须是对象');
    } else {
      Color? readLyricColor(String key) {
        if (lyricsRaw[key] == null) return null;
        final c = parseSkinColor(lyricsRaw[key]);
        if (c == null) errors.add('lyrics.$key 颜色格式无效');
        return c;
      }

      lyrics = SkinLyricsStyle(
        activeColor: readLyricColor('activeColor'),
        inactiveColor: readLyricColor('inactiveColor'),
        outlineColor: readLyricColor('outlineColor'),
      );
    }
  }

  if (errors.isNotEmpty) {
    return SkinParseResult(errors: errors);
  }

  return SkinParseResult(
    skin: PlayerSkin(
      schemaVersion: kSkinSchemaVersion,
      id: id,
      name: name,
      version: version,
      author: author,
      description: description,
      preferredMode: preferredMode,
      palette: palette,
      shape: shape,
      surface: surface,
      typography: typography,
      lyrics: lyrics,
      builtIn: builtIn,
      directoryPath: directoryPath,
    ),
  );
}

/// Parses raw JSON string into a [SkinParseResult].
SkinParseResult parseSkinJson(
  String rawJson, {
  bool builtIn = false,
  String? directoryPath,
}) {
  try {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      return const SkinParseResult(errors: ['皮肤配置根节点必须是 JSON 对象']);
    }
    return parseSkinManifest(
      decoded,
      builtIn: builtIn,
      directoryPath: directoryPath,
    );
  } on FormatException {
    return const SkinParseResult(errors: ['皮肤配置文件语法有误，请检查括号与引号']);
  }
}

/// Runtime ThemeExtension carrying resolved skin tokens for widgets.
class AppSkinTheme extends ThemeExtension<AppSkinTheme> {
  final String skinId;
  final double cardRadius;
  final double itemRadius;
  final double cardOpacity;
  final File? backgroundImageFile;
  final BoxFit backgroundFit;
  final double backgroundOpacity;
  final double backgroundBlur;
  final Color? overlayScrim;
  final double overlayOpacity;
  final Color? lyricActiveColor;
  final Color? lyricInactiveColor;

  const AppSkinTheme({
    this.skinId = kDefaultSkinId,
    this.cardRadius = 26,
    this.itemRadius = 20,
    this.cardOpacity = 1.0,
    this.backgroundImageFile,
    this.backgroundFit = BoxFit.cover,
    this.backgroundOpacity = 0.0,
    this.backgroundBlur = 0.0,
    this.overlayScrim,
    this.overlayOpacity = 0.0,
    this.lyricActiveColor,
    this.lyricInactiveColor,
  });

  bool get hasBackgroundImage =>
      backgroundImageFile != null && backgroundOpacity > 0.001;

  static AppSkinTheme of(BuildContext context) {
    return Theme.of(context).extension<AppSkinTheme>() ?? const AppSkinTheme();
  }

  @override
  AppSkinTheme copyWith({
    String? skinId,
    double? cardRadius,
    double? itemRadius,
    double? cardOpacity,
    File? backgroundImageFile,
    BoxFit? backgroundFit,
    double? backgroundOpacity,
    double? backgroundBlur,
    Color? overlayScrim,
    double? overlayOpacity,
    Color? lyricActiveColor,
    Color? lyricInactiveColor,
  }) {
    return AppSkinTheme(
      skinId: skinId ?? this.skinId,
      cardRadius: cardRadius ?? this.cardRadius,
      itemRadius: itemRadius ?? this.itemRadius,
      cardOpacity: cardOpacity ?? this.cardOpacity,
      backgroundImageFile: backgroundImageFile ?? this.backgroundImageFile,
      backgroundFit: backgroundFit ?? this.backgroundFit,
      backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
      backgroundBlur: backgroundBlur ?? this.backgroundBlur,
      overlayScrim: overlayScrim ?? this.overlayScrim,
      overlayOpacity: overlayOpacity ?? this.overlayOpacity,
      lyricActiveColor: lyricActiveColor ?? this.lyricActiveColor,
      lyricInactiveColor: lyricInactiveColor ?? this.lyricInactiveColor,
    );
  }

  @override
  AppSkinTheme lerp(ThemeExtension<AppSkinTheme>? other, double t) {
    if (other is! AppSkinTheme) return this;
    return AppSkinTheme(
      skinId: t < 0.5 ? skinId : other.skinId,
      cardRadius: _lerpDouble(cardRadius, other.cardRadius, t),
      itemRadius: _lerpDouble(itemRadius, other.itemRadius, t),
      cardOpacity: _lerpDouble(cardOpacity, other.cardOpacity, t),
      backgroundImageFile:
          t < 0.5 ? backgroundImageFile : other.backgroundImageFile,
      backgroundFit: t < 0.5 ? backgroundFit : other.backgroundFit,
      backgroundOpacity:
          _lerpDouble(backgroundOpacity, other.backgroundOpacity, t),
      backgroundBlur: _lerpDouble(backgroundBlur, other.backgroundBlur, t),
      overlayScrim: Color.lerp(overlayScrim, other.overlayScrim, t),
      overlayOpacity: _lerpDouble(overlayOpacity, other.overlayOpacity, t),
      lyricActiveColor: Color.lerp(lyricActiveColor, other.lyricActiveColor, t),
      lyricInactiveColor:
          Color.lerp(lyricInactiveColor, other.lyricInactiveColor, t),
    );
  }

  static double _lerpDouble(double a, double b, double t) => a + (b - a) * t;
}

/// Built-in skins bundled with the player.
const List<PlayerSkin> kBuiltInSkins = [
  PlayerSkin(
    id: kDefaultSkinId,
    name: '默认皮肤',
    version: '1.0.0',
    author: 'Mikazsuki',
    description: '跟随下方的明暗模式、主题色与界面风格设置',
    builtIn: true,
  ),
  PlayerSkin(
    id: 'crimson-vinyl',
    name: '朱红暮色',
    version: '1.0.0',
    author: 'Mikazsuki',
    description: '与发布页同源的纸白、墨黑与朱红黑胶唱片质感',
    palette: SkinPalette(
      seed: Color(0xFFDF2D21),
      scheme: ColorSchemeStyle.tonalSpot,
      light: SkinColorOverrides(
        primary: Color(0xFFC8281E),
        surface: Color(0xFFFAF6EE),
        surfaceContainer: Color(0xFFF1E9DB),
        surfaceContainerHigh: Color(0xFFE9DFCE),
        onSurface: Color(0xFF171312),
        onSurfaceVariant: Color(0xFF61554D),
        outline: Color(0xFFD5C7B4),
      ),
      dark: SkinColorOverrides(
        primary: Color(0xFFFF5A4E),
        surface: Color(0xFF120F10),
        surfaceContainer: Color(0xFF1C1718),
        surfaceContainerHigh: Color(0xFF262022),
        onSurface: Color(0xFFF6EFE6),
        onSurfaceVariant: Color(0xFFB5A89C),
        outline: Color(0xFF3E3335),
      ),
    ),
    shape: SkinShape(
      cardRadius: 16,
      itemRadius: 12,
      buttonStyle: SkinButtonStyle.rounded,
      buttonRadius: 12,
      borderWidth: 1,
      showBorder: true,
    ),
    lyrics: SkinLyricsStyle(activeColor: Color(0xFFFF5A4E)),
    builtIn: true,
  ),
  PlayerSkin(
    id: 'midnight-amber',
    name: '午夜黑胶',
    version: '1.0.0',
    author: 'Mikazsuki',
    description: '深炭黑底色搭配暖琥珀金，适合夜间专注听歌',
    preferredMode: ThemeMode.dark,
    palette: SkinPalette(
      seed: Color(0xFFE5A93C),
      scheme: ColorSchemeStyle.tonalSpot,
      light: SkinColorOverrides(
        primary: Color(0xFF9A6700),
        surface: Color(0xFFFAF6EC),
        surfaceContainer: Color(0xFFF2EAD8),
        onSurface: Color(0xFF1F1B14),
        outline: Color(0xFFD6C9B0),
      ),
      dark: SkinColorOverrides(
        primary: Color(0xFFF2B84B),
        secondary: Color(0xFFD2B88A),
        surface: Color(0xFF11100F),
        surfaceContainer: Color(0xFF1B1917),
        surfaceContainerHigh: Color(0xFF24211E),
        onSurface: Color(0xFFF3EDE2),
        onSurfaceVariant: Color(0xFFA89E90),
        outline: Color(0xFF3A342C),
      ),
    ),
    shape: SkinShape(
      cardRadius: 18,
      itemRadius: 12,
      buttonStyle: SkinButtonStyle.rounded,
      buttonRadius: 14,
      borderWidth: 1,
      showBorder: true,
    ),
    lyrics: SkinLyricsStyle(activeColor: Color(0xFFF2B84B)),
    builtIn: true,
  ),
  PlayerSkin(
    id: 'mist-glass',
    name: '雾青极简',
    version: '1.0.0',
    author: 'Mikazsuki',
    description: '柔和低饱和青灰与圆润大卡片，轻松通透',
    palette: SkinPalette(
      seed: Color(0xFF2B8A8A),
      scheme: ColorSchemeStyle.tonalSpot,
      light: SkinColorOverrides(
        primary: Color(0xFF1F7A7A),
        surface: Color(0xFFF4F8F8),
        surfaceContainer: Color(0xFFE9F1F1),
        surfaceContainerHigh: Color(0xFFDFEAEA),
        onSurface: Color(0xFF162223),
        onSurfaceVariant: Color(0xFF526668),
        outline: Color(0xFFC5D6D6),
      ),
      dark: SkinColorOverrides(
        primary: Color(0xFF6AD4D4),
        surface: Color(0xFF0F1617),
        surfaceContainer: Color(0xFF172224),
        surfaceContainerHigh: Color(0xFF202E30),
        onSurface: Color(0xFFE7F2F2),
        onSurfaceVariant: Color(0xFF96B0B2),
        outline: Color(0xFF2E4245),
      ),
    ),
    shape: SkinShape(
      cardRadius: 26,
      itemRadius: 18,
      buttonStyle: SkinButtonStyle.pill,
      borderWidth: 1,
      showBorder: false,
    ),
    builtIn: true,
  ),
];
