import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';

/// Apple Music / AppleNowPlaying-inspired living fluid gradient backdrop.
///
/// Flows gently while [isPlaying] is true and settles calmly when paused or
/// when system reduced-motion is enabled. Uses small cached cover textures
/// plus harmonic color orbs for smooth GPU performance across desktop & mobile.
class AppleFluidBackdrop extends StatefulWidget {
  final String artUrl;
  final Color accentColor;
  final bool isPlaying;

  const AppleFluidBackdrop({
    super.key,
    required this.artUrl,
    required this.accentColor,
    required this.isPlaying,
  });

  @override
  State<AppleFluidBackdrop> createState() => _AppleFluidBackdropState();
}

class _AppleFluidBackdropState extends State<AppleFluidBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );

  @override
  void initState() {
    super.initState();
    if (widget.isPlaying) {
      _controller.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant AppleFluidBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (widget.isPlaying && !reduced) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      if (_controller.isAnimating) {
        _controller.stop(canceled: false);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hsl = HSLColor.fromColor(widget.accentColor);
    final deepBase = hsl
        .withLightness((hsl.lightness * 0.20).clamp(0.06, 0.14))
        .withSaturation((hsl.saturation * 0.85).clamp(0.20, 0.65))
        .toColor();
    final orbA = hsl
        .withHue((hsl.hue + 24) % 360)
        .withLightness((hsl.lightness * 0.58).clamp(0.28, 0.56))
        .withSaturation((hsl.saturation * 1.1).clamp(0.35, 0.88))
        .toColor();
    final orbB = hsl
        .withHue((hsl.hue + 318) % 360)
        .withLightness((hsl.lightness * 0.48).clamp(0.22, 0.48))
        .withSaturation((hsl.saturation * 1.05).clamp(0.30, 0.82))
        .toColor();

    return RepaintBoundary(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 900),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(
          fit: StackFit.expand,
          children: [...previous, ?current],
        ),
        child: Stack(
          key: ValueKey('${widget.artUrl}|${widget.accentColor.toARGB32()}'),
          fit: StackFit.expand,
          children: [
            ColoredBox(color: deepBase),
            AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                final t = _controller.value * 2 * math.pi;
                final dx1 = math.sin(t) * 0.08;
                final dy1 = math.cos(t * 0.8) * 0.07;
                final rot1 = math.sin(t * 0.5) * 0.14;
                final dx2 = math.cos(t * 0.7) * 0.09;
                final dy2 = math.sin(t * 0.9) * 0.08;
                final rot2 = -math.cos(t * 0.5) * 0.16;

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (widget.artUrl.isNotEmpty) ...[
                      // Primary blurred album fluid layer
                      Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..translateByDouble(dx1 * 280, dy1 * 280, 0, 1)
                          ..rotateZ(rot1)
                          ..scaleByDouble(1.42, 1.42, 1, 1),
                        child: ImageFiltered(
                          imageFilter: ui.ImageFilter.blur(
                            sigmaX: 62,
                            sigmaY: 62,
                            tileMode: ui.TileMode.clamp,
                          ),
                          child: Opacity(
                            opacity: 0.78,
                            child: CachedImage(
                              imageUrl: widget.artUrl,
                              borderRadius: 0,
                              pWidth: 120,
                              pHeight: 120,
                            ),
                          ),
                        ),
                      ),
                      // Counter-drifting luminous layer for organic Apple Music mesh flow
                      Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..translateByDouble(dx2 * 240, dy2 * 240, 0, 1)
                          ..rotateZ(rot2)
                          ..scaleByDouble(1.55, 1.55, 1, 1),
                        child: ImageFiltered(
                          imageFilter: ui.ImageFilter.blur(
                            sigmaX: 84,
                            sigmaY: 84,
                            tileMode: ui.TileMode.clamp,
                          ),
                          child: Opacity(
                            opacity: 0.42,
                            child: CachedImage(
                              imageUrl: widget.artUrl,
                              borderRadius: 0,
                              pWidth: 100,
                              pHeight: 100,
                            ),
                          ),
                        ),
                      ),
                    ],
                    // Drifting harmonic color orbs
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(
                            -0.55 + math.sin(t) * 0.35,
                            -0.45 + math.cos(t) * 0.30,
                          ),
                          radius: 0.95,
                          colors: [
                            orbA.withValues(alpha: 0.46),
                            orbA.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(
                            0.55 + math.cos(t * 0.9) * 0.35,
                            0.45 + math.sin(t * 0.8) * 0.30,
                          ),
                          radius: 1.05,
                          colors: [
                            orbB.withValues(alpha: 0.44),
                            orbB.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            // Soft cinematic readability scrim so white lyrics always pop
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x52080A10),
                    Color(0x6E07090F),
                    Color(0xA606070C),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Builds the cohesive dark glass ThemeData used by Apple Music Now Playing mode.
ThemeData buildAppleNowPlayingTheme(Color accent) {
  final palette =
      ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: Colors.white,
        secondary: accent,
        onPrimary: const Color(0xFF141418),
        surface: Colors.transparent,
        onSurface: Colors.white,
        onSurfaceVariant: Colors.white70,
        secondaryContainer: const Color(0x26FFFFFF),
        onSecondaryContainer: Colors.white,
        primaryContainer: const Color(0x33FFFFFF),
        onPrimaryContainer: Colors.white,
        surfaceContainerHighest: const Color(0x28FFFFFF),
        outlineVariant: const Color(0x30FFFFFF),
      );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: palette,
    fontFamily: 'NotoSansSC',
    scaffoldBackgroundColor: Colors.transparent,
    sliderTheme: const SliderThemeData(
      trackHeight: 4,
      activeTrackColor: Colors.white,
      inactiveTrackColor: Color(0x38FFFFFF),
      thumbColor: Colors.white,
      overlayShape: RoundSliderOverlayShape(overlayRadius: 12),
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
    ),
  );
}
