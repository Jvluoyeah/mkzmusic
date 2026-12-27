import 'package:flutter/material.dart';

/// Special preset ID that dynamically derives played colors from the active app
/// theme seed color while keeping crisp white unplayed lyrics.
const String kLyricColorFollowTheme = 'follow_theme';

/// Preset ID assigned automatically when the user customizes any lyric color or
/// gradient stop manually.
const String kLyricColorCustom = 'custom';

/// Default unplayed base color matching existing native overlays (ARGB).
const int kDefaultLyricUnplayedArgb = 0xF5FAFCFF;

/// Built-in desktop lyrics color / gradient preset.
class LyricColorPreset {
  final String id;
  final String name;
  final int playedStart;
  final int playedEnd;
  final bool playedGradient;
  final int unplayedStart;
  final int unplayedEnd;
  final bool unplayedGradient;
  final bool gradientVertical;

  const LyricColorPreset({
    required this.id,
    required this.name,
    required this.playedStart,
    required this.playedEnd,
    required this.playedGradient,
    required this.unplayedStart,
    required this.unplayedEnd,
    required this.unplayedGradient,
    required this.gradientVertical,
  });

  bool get isFollowTheme => id == kLyricColorFollowTheme;
}

/// Concrete ARGB colors ready for native renderers and the live settings
/// preview. When `playedStart == playedEnd`, renderers draw a solid fill; when
/// they differ, renderers draw a 2-stop linear gradient.
class ResolvedLyricColors {
  final int playedStart;
  final int playedEnd;
  final int unplayedStart;
  final int unplayedEnd;
  final bool gradientVertical;
  final bool isFollowTheme;

  const ResolvedLyricColors({
    required this.playedStart,
    required this.playedEnd,
    required this.unplayedStart,
    required this.unplayedEnd,
    required this.gradientVertical,
    required this.isFollowTheme,
  });

  bool get hasPlayedGradient => playedStart != playedEnd;
  bool get hasUnplayedGradient => unplayedStart != unplayedEnd;

  Color get playedStartColor => Color(playedStart);
  Color get playedEndColor => Color(playedEnd);
  Color get unplayedStartColor => Color(unplayedStart);
  Color get unplayedEndColor => Color(unplayedEnd);

  /// Derives the classic theme-coupled gradient used when preset is
  /// [kLyricColorFollowTheme].
  factory ResolvedLyricColors.fromThemeSeed(Color seed) {
    final r = (seed.r * 255).round().clamp(0, 255);
    final g = (seed.g * 255).round().clamp(0, 255);
    final b = (seed.b * 255).round().clamp(0, 255);
    final lr = (r + 50).clamp(0, 255);
    final lg = (g + 50).clamp(0, 255);
    final lb = (b + 50).clamp(0, 255);
    final kr = (lr + 35).clamp(0, 255);
    final kg = (lg + 35).clamp(0, 255);
    final kb = (lb + 35).clamp(0, 255);
    return ResolvedLyricColors(
      playedStart: (0xFF << 24) | (lr << 16) | (lg << 8) | lb,
      playedEnd: (0xFF << 24) | (kr << 16) | (kg << 8) | kb,
      unplayedStart: kDefaultLyricUnplayedArgb,
      unplayedEnd: kDefaultLyricUnplayedArgb,
      gradientVertical: false,
      isFollowTheme: true,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ResolvedLyricColors &&
            playedStart == other.playedStart &&
            playedEnd == other.playedEnd &&
            unplayedStart == other.unplayedStart &&
            unplayedEnd == other.unplayedEnd &&
            gradientVertical == other.gradientVertical &&
            isFollowTheme == other.isFollowTheme;
  }

  @override
  int get hashCode => Object.hash(
    playedStart,
    playedEnd,
    unplayedStart,
    unplayedEnd,
    gradientVertical,
    isFollowTheme,
  );
}

const List<LyricColorPreset> kLyricColorPresets = [
  LyricColorPreset(
    id: kLyricColorFollowTheme,
    name: '跟随主题',
    playedStart: 0xFF50FF92,
    playedEnd: 0xFF73FFB5,
    playedGradient: true,
    unplayedStart: kDefaultLyricUnplayedArgb,
    unplayedEnd: kDefaultLyricUnplayedArgb,
    unplayedGradient: false,
    gradientVertical: false,
  ),
  LyricColorPreset(
    id: 'vibrant_purple',
    name: '活力紫',
    playedStart: 0xFFEDE5FF,
    playedEnd: 0xFF9B72FF,
    playedGradient: true,
    unplayedStart: 0xFFF9FAFF,
    unplayedEnd: 0xFFD9DFF2,
    unplayedGradient: true,
    gradientVertical: true,
  ),
  LyricColorPreset(
    id: 'lunote_jade',
    name: '月律青光',
    playedStart: 0xFFC2FFE6,
    playedEnd: 0xFF1ED760,
    playedGradient: true,
    unplayedStart: 0xFFF7FFFC,
    unplayedEnd: 0xFFCDEEE0,
    unplayedGradient: true,
    gradientVertical: true,
  ),
  LyricColorPreset(
    id: 'aurora_blue',
    name: '极光冰蓝',
    playedStart: 0xFFB8F7FF,
    playedEnd: 0xFF3B82F6,
    playedGradient: true,
    unplayedStart: 0xFFF4F9FF,
    unplayedEnd: 0xFFCBD9F0,
    unplayedGradient: true,
    gradientVertical: true,
  ),
  LyricColorPreset(
    id: 'sunset_amber',
    name: '落日余晖',
    playedStart: 0xFFFFE59D,
    playedEnd: 0xFFFF5E7E,
    playedGradient: true,
    unplayedStart: 0xFFFFF8F0,
    unplayedEnd: 0xFFF2D6C8,
    unplayedGradient: true,
    gradientVertical: false,
  ),
  LyricColorPreset(
    id: 'sakura_rose',
    name: '樱花微醺',
    playedStart: 0xFFFFE0EE,
    playedEnd: 0xFFEC4899,
    playedGradient: true,
    unplayedStart: 0xFFFFF7FB,
    unplayedEnd: 0xFFECD8E6,
    unplayedGradient: true,
    gradientVertical: true,
  ),
  LyricColorPreset(
    id: 'champagne_gold',
    name: '黑金流光',
    playedStart: 0xFFFFF3C4,
    playedEnd: 0xFFF59E0B,
    playedGradient: true,
    unplayedStart: 0xFFFAF6EE,
    unplayedEnd: 0xFFD6C5AA,
    unplayedGradient: true,
    gradientVertical: true,
  ),
  LyricColorPreset(
    id: 'neon_cyber',
    name: '赛博霓虹',
    playedStart: 0xFF67E8F9,
    playedEnd: 0xFFE879F9,
    playedGradient: true,
    unplayedStart: 0xFFF0F4FF,
    unplayedEnd: 0xFFC7D2FE,
    unplayedGradient: true,
    gradientVertical: false,
  ),
  LyricColorPreset(
    id: 'pure_snow',
    name: '初雪纯白',
    playedStart: 0xFFFFFFFF,
    playedEnd: 0xFFFFFFFF,
    playedGradient: false,
    unplayedStart: 0xFFE2E8F0,
    unplayedEnd: 0xFFE2E8F0,
    unplayedGradient: false,
    gradientVertical: true,
  ),
];

LyricColorPreset? findLyricColorPreset(String id) {
  for (final preset in kLyricColorPresets) {
    if (preset.id == id) return preset;
  }
  return null;
}

/// Calibrated outline rendering parameters that keep high-luminance custom
/// outline colors crisp instead of glaring like a thick neon halo.
class CalibratedLyricOutline {
  final Color color;
  final double strokeWidth;
  final double shadowOpacity;

  const CalibratedLyricOutline({
    required this.color,
    required this.strokeWidth,
    required this.shadowOpacity,
  });

  bool get hasOutline => ((color.toARGB32() >> 24) & 0xFF) > 0 && strokeWidth > 0;
}

/// Calibrates desktop lyric outline opacity, stroke width, and drop-shadow
/// strength for [outlineArgb] at a given proportional [baseWidth].
///
/// Mirrors the native Windows / Linux / Android renderers so the live preview
/// matches on-screen desktop lyrics 1:1.
CalibratedLyricOutline calibrateLyricOutline(int outlineArgb, double baseWidth) {
  final a = (outlineArgb >> 24) & 0xFF;
  if (a == 0 || baseWidth <= 0) {
    return const CalibratedLyricOutline(
      color: Color(0x00000000),
      strokeWidth: 0,
      shadowOpacity: 0.58,
    );
  }
  final r = (outlineArgb >> 16) & 0xFF;
  final g = (outlineArgb >> 8) & 0xFF;
  final b = outlineArgb & 0xFF;
  final lum = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
  if (lum <= 0.42) {
    return CalibratedLyricOutline(
      color: Color(outlineArgb),
      strokeWidth: baseWidth,
      shadowOpacity: 0.58,
    );
  }
  final t = ((lum - 0.42) / 0.58).clamp(0.0, 1.0);
  final maxAlpha = (255.0 - 71.0 * t).round().clamp(160, 255);
  final effectiveAlpha = a > maxAlpha ? maxAlpha : a;
  final effectiveWidth = baseWidth * (1.0 - 0.22 * t);
  final effectiveShadow = 0.58 - 0.26 * t;
  return CalibratedLyricOutline(
    color: Color((effectiveAlpha << 24) | (outlineArgb & 0x00FFFFFF)),
    strokeWidth: effectiveWidth,
    shadowOpacity: effectiveShadow,
  );
}
