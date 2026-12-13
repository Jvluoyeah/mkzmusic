import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../common/player_keys.dart';

Color playerLight(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  final hue = HSLColor.fromColor(scheme.secondary);
  return hue
      .withSaturation(hue.saturation.clamp(.42, .78))
      .withLightness(scheme.brightness == Brightness.dark ? .75 : .52)
      .toColor();
}

class AlbumLight extends StatelessWidget {
  const AlbumLight({
    super.key,
    required this.radius,
    required this.playing,
    this.reflectCover = false,
    required this.child,
  });
  final double radius;
  final bool playing;
  final bool reflectCover;
  final Widget child;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playerKeys,
    child: child,
    builder: (context, art) {
      final enabled = playerKeys.lights.contains(PlayerGlow.cover);
      if (reflectCover) {
        // Share the decoded artwork, keeping the foreground sharp.
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: AnimatedOpacity(
                    opacity: enabled ? (playing ? .42 : .24) : 0,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 500),
                    curve: Curves.easeInOut,
                    child: Transform.translate(
                      offset: const Offset(0, 13),
                      child: Transform.scale(
                        scale: .93,
                        child: RepaintBoundary(
                          child: ImageFiltered(
                            imageFilter: ui.ImageFilter.blur(
                              sigmaX: 24,
                              sigmaY: 24,
                              tileMode: ui.TileMode.decal,
                            ),
                            child: art,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            art!,
          ],
        );
      }
      final tone = playerLight(context);
      return AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 460),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: tone.withAlpha(playing ? 138 : 84),
                    blurRadius: 56,
                    spreadRadius: 3,
                    offset: const Offset(0, 9),
                  ),
                  BoxShadow(
                    color: tone.withAlpha(playing ? 105 : 72),
                    blurRadius: 18,
                  ),
                ]
              : const [],
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            width: 1.2,
            color: enabled ? Colors.white38 : Colors.transparent,
          ),
        ),
        child: art,
      );
    },
  );
}

class ProgressLight extends StatelessWidget {
  const ProgressLight({super.key, required this.child, this.intensity = 1});
  final double intensity;
  final Widget child;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playerKeys,
    child: child,
    builder: (context, slider) {
      final theme = SliderTheme.of(context);
      return SliderTheme(
        data: playerKeys.lights.contains(PlayerGlow.progress)
            ? theme.copyWith(
                trackShape: _LightTrack(playerLight(context), intensity),
              )
            : theme,
        child: slider!,
      );
    },
  );
}

class _LightTrack extends RoundedRectSliderTrackShape {
  const _LightTrack(this.tint, this.intensity);
  final double intensity;
  final Color tint;
  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    final bounds = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final start = Offset(
      textDirection == TextDirection.ltr ? bounds.left : bounds.right,
      thumbCenter.dy,
    );
    final canvas = context.canvas;
    if (isEnabled) {
      canvas.drawLine(
        start,
        thumbCenter,
        Paint()
          ..color = tint.withAlpha((195 * intensity).round())
          ..strokeWidth = bounds.height + 4 * intensity
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawCircle(
        thumbCenter,
        5 + 7 * intensity,
        Paint()
          ..color = tint.withAlpha((210 * intensity).round())
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 + 4 * intensity),
      );
    }
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: 0,
    );
    if (isEnabled && (thumbCenter - start).distance > 1) {
      canvas.drawLine(
        start,
        thumbCenter,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = bounds.height
          ..shader =
              LinearGradient(
                begin: textDirection == TextDirection.ltr
                    ? Alignment.centerLeft
                    : Alignment.centerRight,
                end: textDirection == TextDirection.ltr
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                colors: [tint, sliderTheme.activeTrackColor!],
              ).createShader(
                Rect.fromPoints(
                  start - const Offset(0, 1),
                  thumbCenter + const Offset(0, 1),
                ),
              ),
      );
    }
  }
}
