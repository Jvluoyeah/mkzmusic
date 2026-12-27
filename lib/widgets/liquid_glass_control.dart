import 'package:flutter/material.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';

/// Apple-inspired Liquid Glass control card featuring a live optical preview
/// banner with real [Md3eLiquidGlass] floating controls, a continuous clear-to-
/// frosted slider flanked by matching glass icons and subtle detent ticks, and
/// a compact quality tier switcher (`无 / 标准 / 极致`).
class Md3eLiquidGlassControl extends StatelessWidget {
  final LiquidGlassLevel level;
  final double tint;
  final ValueChanged<LiquidGlassLevel> onLevelChanged;
  final ValueChanged<double> onTintChanged;
  final ValueChanged<double>? onTintChangeEnd;

  const Md3eLiquidGlassControl({
    super.key,
    required this.level,
    required this.tint,
    required this.onLevelChanged,
    required this.onTintChanged,
    this.onTintChangeEnd,
  });

  String _tintLabel() {
    if (level == LiquidGlassLevel.off) return '已关闭模糊';
    final pct = (tint.clamp(0.0, 1.0) * 100).round();
    final stage = tint < 0.28
        ? '通透'
        : tint < 0.72
        ? '均衡'
        : '磨砂';
    return '$stage · $pct%';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final clampedTint = tint.clamp(0.0, 1.0);
    final metrics = AppLayoutMetrics.of(context);

    return Container(
      decoration: ShapeDecoration(
        color: cs.surfaceContainerLow,
        shape: squircleShape(
          22,
          side: BorderSide(
            color: cs.outlineVariant.withAlpha(isDark ? 65 : 95),
            width: 0.9,
          ),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      padding: EdgeInsets.all(metrics.compact ? 14 : 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 560;
          final previewWidth = isWide
              ? (constraints.maxWidth * 0.64).clamp(340.0, 480.0)
              : constraints.maxWidth;
          final previewAndSlider = SizedBox(
            width: previewWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _LiquidGlassPreviewCard(
                  level: level,
                  tint: clampedTint,
                  height: isWide ? 224 : 204,
                ),
                const SizedBox(height: 12),
                _AppleGlassSlider(
                  value: clampedTint,
                  muted: level == LiquidGlassLevel.off,
                  onChanged: onTintChanged,
                  onChangeEnd: onTintChangeEnd ?? onTintChanged,
                ),
              ],
            ),
          );

          final qualityRow = Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '玻璃质感档位',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      level.description,
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Md3eConnectedButtonGroup<LiquidGlassLevel>(
                dense: true,
                selected: level,
                segments: const [
                  Md3eSegment(value: LiquidGlassLevel.off, label: '无'),
                  Md3eSegment(value: LiquidGlassLevel.standard, label: '标准'),
                  Md3eSegment(value: LiquidGlassLevel.ultra, label: '极致'),
                ],
                onSelected: onLevelChanged,
              ),
            ],
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4, right: 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '通透与磨砂调节',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: cs.onSurface,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _StatusChip(
                              label: _tintLabel(),
                              active: level != LiquidGlassLevel.off,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '向左更清透折射，向右更柔雾磨砂并提升文字对比度。拖动下方滑条可实时预览全站玻璃效果。',
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.55,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    previewAndSlider,
                  ],
                )
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '液态玻璃通透度',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    _StatusChip(
                      label: _tintLabel(),
                      active: level != LiquidGlassLevel.off,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                previewAndSlider,
              ],
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Divider(
                  height: 1,
                  color: cs.outlineVariant.withAlpha(isDark ? 60 : 85),
                ),
              ),
              if (isWide)
                qualityRow
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '玻璃质感档位',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                        Md3eConnectedButtonGroup<LiquidGlassLevel>(
                          dense: true,
                          selected: level,
                          segments: const [
                            Md3eSegment(
                              value: LiquidGlassLevel.off,
                              label: '无',
                            ),
                            Md3eSegment(
                              value: LiquidGlassLevel.standard,
                              label: '标准',
                            ),
                            Md3eSegment(
                              value: LiquidGlassLevel.ultra,
                              label: '极致',
                            ),
                          ],
                          onSelected: onLevelChanged,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      level.description,
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String label;
  final bool active;

  const _StatusChip({required this.label, required this.active});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: active
            ? cs.primaryContainer.withAlpha(170)
            : cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: active ? cs.onPrimaryContainer : cs.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Live scenic preview card with floating real [Md3eLiquidGlass] controls so
/// users can immediately judge translucency, refraction, and readability.
class _LiquidGlassPreviewCard extends StatelessWidget {
  final LiquidGlassLevel level;
  final double tint;
  final double height;

  const _LiquidGlassPreviewCard({
    required this.level,
    required this.tint,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final clearLightBoost =
        !isDark && level != LiquidGlassLevel.off && tint < 0.35;
    final fg = isDark ? Colors.white : const Color(0xFF14161A);
    final subtleFg = isDark
        ? Colors.white.withAlpha(190)
        : const Color(0xFF14161A).withAlpha(170);
    final iconShadows = clearLightBoost
        ? const [Shadow(color: Color(0x88FFFFFF), blurRadius: 5)]
        : null;
    final glassBase = isDark ? const Color(0xFF1E222D) : Colors.white;

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Spring Glows full-bleed artwork backdrop behind the glass bar
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Image.asset(
                      'assets/images/glass_preview_spring.webp',
                      width: double.infinity,
                      height: double.infinity,
                      fit: BoxFit.cover,
                      alignment: const Alignment(0, -0.18),
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (_, _, _) => const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFFE62728),
                              Color(0xFF1F5E48),
                              Color(0xFF1D2434),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    height: 44,
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    color: isDark
                        ? const Color(0xFF1C1E26)
                        : const Color(0xFFEFECE6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '春が灯り - When Spring Glows',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                              color: isDark
                                  ? Colors.white.withAlpha(235)
                                  : const Color(0xFF1A1B1E),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '米津玄師',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? Colors.white.withAlpha(145)
                                : const Color(0xFF1A1B1E).withAlpha(135),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // Live floating Liquid Glass toolbar reacting to slider in real time
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Md3eGlassScope(
                  level: level,
                  tint: tint,
                  child: Row(
                    children: [
                      Md3eLiquidGlass(
                        borderRadius: BorderRadius.circular(999),
                        blurSigma: 24,
                        opacity: 0.62,
                        tintColor: glassBase,
                        child: SizedBox(
                          height: 42,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.ios_share_rounded,
                                  size: 19,
                                  color: fg,
                                  shadows: iconShadows,
                                ),
                                const SizedBox(width: 16),
                                Icon(
                                  Icons.more_horiz_rounded,
                                  size: 20,
                                  color: fg,
                                  shadows: iconShadows,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Md3eLiquidGlass(
                        borderRadius: BorderRadius.circular(999),
                        blurSigma: 24,
                        opacity: 0.62,
                        tintColor: glassBase,
                        child: SizedBox(
                          width: 42,
                          height: 42,
                          child: Icon(
                            Icons.filter_none_rounded,
                            size: 18,
                            color: fg,
                            shadows: iconShadows,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Md3eLiquidGlass(
                          borderRadius: BorderRadius.circular(999),
                          blurSigma: 24,
                          opacity: 0.62,
                          tintColor: glassBase,
                          child: SizedBox(
                            height: 42,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.search_rounded,
                                    size: 19,
                                    color: subtleFg,
                                    shadows: iconShadows,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      '搜索',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w500,
                                        color: subtleFg,
                                        shadows: iconShadows,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Subtle perimeter framing
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: cs.outlineVariant.withAlpha(isDark ? 65 : 75),
                      width: 1,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Apple-style continuous glass translucency slider with clear (hollow squares)
/// and frosted (filled squares) endpoint buttons, white capsule thumb, and
/// three subtle reference tick marks underneath.
class _AppleGlassSlider extends StatelessWidget {
  final double value;
  final bool muted;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  const _AppleGlassSlider({
    required this.value,
    required this.muted,
    required this.onChanged,
    required this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconColor = cs.onSurfaceVariant.withAlpha(muted ? 120 : 210);
    final activeTrack = muted
        ? cs.outlineVariant
        : cs.safePrimaryFill;
    final inactiveTrack = cs.onSurface.withAlpha(isDark ? 42 : 30);
    final tickColor = cs.onSurfaceVariant.withAlpha(isDark ? 110 : 95);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Tooltip(
          message: '清透玻璃',
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              onChanged(0.0);
              onChangeEnd(0.0);
            },
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: _OverlappingSquaresIcon(
                filled: false,
                color: iconColor,
                size: 20,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 6,
                  activeTrackColor: activeTrack,
                  inactiveTrackColor: inactiveTrack,
                  overlayColor: activeTrack.withAlpha(24),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 16,
                  ),
                  thumbShape: _AppleCapsuleThumbShape(
                    isDark: isDark,
                    borderColor: cs.outlineVariant.withAlpha(isDark ? 60 : 90),
                  ),
                  trackShape: const RoundedRectSliderTrackShape(),
                ),
                child: Slider(
                  value: value.clamp(0.0, 1.0),
                  min: 0.0,
                  max: 1.0,
                  onChanged: onChanged,
                  onChangeEnd: onChangeEnd,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 15),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = 0; i < 3; i++)
                      Container(
                        width: 3,
                        height: 3,
                        decoration: BoxDecoration(
                          color: tickColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        Tooltip(
          message: '柔雾磨砂',
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              onChanged(1.0);
              onChangeEnd(1.0);
            },
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: _OverlappingSquaresIcon(
                filled: true,
                color: iconColor,
                size: 20,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Horizontal capsule slider thumb modeled after macOS/iOS Liquid Glass slider.
class _AppleCapsuleThumbShape extends SliderComponentShape {
  final bool isDark;
  final Color borderColor;

  const _AppleCapsuleThumbShape({
    required this.isDark,
    required this.borderColor,
  });

  static const double _width = 30.0;
  static const double _height = 19.0;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size(_width, _height);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final grow = 1.0 + 0.06 * activationAnimation.value;
    final w = _width * grow;
    final h = _height * grow;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: w, height: h),
      Radius.circular(h / 2),
    );

    // Soft elevated drop shadow
    canvas.drawRRect(
      rrect.shift(const Offset(0, 1.8)),
      Paint()
        ..color = Colors.black.withAlpha(isDark ? 110 : 52)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5),
    );

    // Crisp white pill body
    canvas.drawRRect(
      rrect,
      Paint()..color = Colors.white,
    );

    // Subtle rim definition so the white pill stays crisp on light themes
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }
}

/// Overlapping rounded-squares icon representing Clear (hollow) vs Tinted
/// (filled) Liquid Glass at the two ends of the slider.
class _OverlappingSquaresIcon extends StatelessWidget {
  final bool filled;
  final Color color;
  final double size;

  const _OverlappingSquaresIcon({
    required this.filled,
    required this.color,
    this.size = 20,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _OverlappingSquaresPainter(filled: filled, color: color),
    );
  }
}

class _OverlappingSquaresPainter extends CustomPainter {
  final bool filled;
  final Color color;

  const _OverlappingSquaresPainter({required this.filled, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final backRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(s * 0.08, s * 0.14, s * 0.58, s * 0.54),
      Radius.circular(s * 0.18),
    );
    final frontRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(s * 0.34, s * 0.32, s * 0.58, s * 0.54),
      Radius.circular(s * 0.18),
    );

    if (filled) {
      canvas.drawRRect(
        backRect,
        Paint()
          ..color = color.withValues(alpha: color.a * 0.48)
          ..style = PaintingStyle.fill,
      );
      canvas.drawRRect(
        frontRect,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill,
      );
    } else {
      final stroke = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      canvas.drawRRect(backRect, stroke);
      canvas.drawRRect(frontRect, stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _OverlappingSquaresPainter oldDelegate) =>
      oldDelegate.filled != filled || oldDelegate.color != color;
}
