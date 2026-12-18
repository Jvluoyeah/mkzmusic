import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';

/// Apple Music / AppleNowPlaying-inspired living fluid gradient backdrop.
///
/// Uses ultra-tiny bicubic-upscaled cover textures (no per-frame ImageFilter
/// blur or offscreen saveLayer allocations) with a throttled ambient drift
/// timer so GPU and RAM usage stay minimal in both windowed and fullscreen
/// modes.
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

class _AppleFluidBackdropState extends State<AppleFluidBackdrop> {
  static const _frameInterval = Duration(milliseconds: 50); // ~20 FPS ambient
  static const _cycleSeconds = 28.0;

  Timer? _timer;
  double _phase = 0.0;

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
    final tickerActive = TickerMode.of(context);
    final shouldRun = widget.isPlaying && !reduced && tickerActive;
    if (shouldRun) {
      _timer ??= Timer.periodic(_frameInterval, (_) {
        if (!mounted) return;
        setState(() {
          _phase =
              (_phase + _frameInterval.inMilliseconds / (_cycleSeconds * 1000)) %
              1.0;
        });
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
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

    final t = _phase * 2 * math.pi;
    final dx1 = math.sin(t) * 0.06;
    final dy1 = math.cos(t * 0.8) * 0.05;
    final rot1 = math.sin(t * 0.5) * 0.12;
    final dx2 = math.cos(t * 0.7) * 0.07;
    final dy2 = math.sin(t * 0.9) * 0.06;
    final rot2 = -math.cos(t * 0.5) * 0.14;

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
            if (widget.artUrl.isNotEmpty) ...[
              // Ultra-tiny 24x24 cover stretched with GPU bicubic filtering:
              // smooth organic mesh look with ZERO ImageFilter blur or saveLayer.
              Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..translateByDouble(dx1 * 180, dy1 * 180, 0, 1)
                  ..rotateZ(rot1)
                  ..scaleByDouble(1.36, 1.36, 1, 1),
                child: CachedImage(
                  imageUrl: widget.artUrl,
                  borderRadius: 0,
                  pWidth: 24,
                  pHeight: 24,
                  filterQuality: FilterQuality.high,
                  opacity: 0.78,
                ),
              ),
              Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..translateByDouble(dx2 * 160, dy2 * 160, 0, 1)
                  ..rotateZ(rot2)
                  ..scaleByDouble(1.46, 1.46, 1, 1),
                child: CachedImage(
                  imageUrl: widget.artUrl,
                  borderRadius: 0,
                  pWidth: 16,
                  pHeight: 16,
                  filterQuality: FilterQuality.high,
                  opacity: 0.38,
                ),
              ),
            ],
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(
                    -0.55 + math.sin(t) * 0.35,
                    -0.45 + math.cos(t) * 0.30,
                  ),
                  radius: 0.95,
                  colors: [
                    orbA.withValues(alpha: 0.44),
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
                    orbB.withValues(alpha: 0.42),
                    orbB.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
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
    sliderTheme: SliderThemeData(
      activeTrackColor: Colors.white,
      inactiveTrackColor: Colors.white24,
      thumbColor: Colors.white,
      overlayColor: Colors.white.withValues(alpha: 0.16),
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
    ),
  );
}
