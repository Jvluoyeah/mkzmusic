import 'package:flutter/animation.dart';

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
