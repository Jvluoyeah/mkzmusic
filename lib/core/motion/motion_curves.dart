import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

/// Material 3 Expressive (MD3E) spring curve backed by Flutter's real
/// [SpringSimulation]. Kept inside `lib/core/motion/` so all physics
/// simulation code stays behind the unified motion layer.
class Md3eSpringCurve extends Curve {
  final SpringSimulation _sim;
  final double _durationSeconds;

  Md3eSpringCurve({
    double stiffness = 500,
    double dampingRatio = 0.80,
    double mass = 1.0,
    double durationSeconds = 0.42,
  }) : _durationSeconds = durationSeconds,
       _sim = SpringSimulation(
         SpringDescription.withDampingRatio(
           mass: mass,
           stiffness: stiffness,
           ratio: dampingRatio,
         ),
         0.0,
         1.0,
         0.0,
       );

  @override
  double transformInternal(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    return _sim.x(t * _durationSeconds);
  }
}

/// Native Flutter curves reserved for bounded-range and time-sensitive
/// animations (opacity, color, backdrop, list entry, lyrics scrolling & fill)
/// where spring overshoot must never occur.
abstract final class MotionCurves {
  /// Standard deceleration for opacity, color, and backdrop blends.
  static const Curve effects = Curves.easeOutCubic;

  /// Crisp exit / dismissal opacity curve.
  static const Curve effectsFast = Curves.easeOut;

  /// Smooth, oscillation-free scroll curve for synced lyrics.
  static const Curve lyricsScroll = Curves.easeOutCubic;

  /// Strictly linear progress curve for timestamp-driven karaoke word fill.
  static const Curve lyricsFill = Curves.linear;

  /// Lightweight entrance deceleration for home sections and cards.
  static const Curve listEntrance = Curves.easeOutCubic;

  /// Balanced crossfade for album artwork and ambient backdrop transitions.
  static const Curve coverCrossfade = Curves.easeInOutCubic;

  /// Smooth page-level fade-through curve.
  static const Curve fadeThrough = Curves.easeOutQuad;
}
