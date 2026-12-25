import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter_physics/flutter_physics.dart';

import 'motion_style.dart';

/// Raw harmonic spring parameters with unified mass = 1.0.
class SpringSpec {
  final double stiffness;
  final double damping;
  final double mass;

  const SpringSpec({
    required this.stiffness,
    required this.damping,
    this.mass = 1.0,
  });

  /// Damping ratio zeta = c / (2 * sqrt(m * k)).
  double get dampingRatio => damping / (2.0 * math.sqrt(mass * stiffness));

  /// Scales spring speed by [speedScale] while preserving the exact damping
  /// ratio: k' = k * s^2, c' = c * s.
  SpringSpec scaled(double speedScale) {
    final s = speedScale.clamp(0.5, 2.0);
    if ((s - 1.0).abs() < 1e-6) return this;
    return SpringSpec(
      mass: mass,
      stiffness: stiffness * s * s,
      damping: damping * s,
    );
  }

  /// Critically damped equivalent (zero overshoot) for reduced-motion mode.
  SpringSpec criticallyDamped() {
    final critical = 2.0 * math.sqrt(mass * stiffness);
    return SpringSpec(
      mass: mass,
      stiffness: stiffness * 1.4,
      damping: math.max(damping, critical * 1.2),
    );
  }

  SpringDescription toDescription() => SpringDescription(
    mass: mass,
    stiffness: stiffness,
    damping: damping,
  );

  Spring toSpring({
    double start = 0.0,
    double end = 1.0,
    double initialVelocity = 0.0,
  }) => Spring(
    description: toDescription(),
    start: start,
    end: end,
    initialVelocity: initialVelocity,
  );
}

/// Centralized spring parameters and base durations for Lunote's
/// Natural (default) and Fluid (expressive) motion styles.
abstract final class MotionPresets {
  static const Map<MotionScene, SpringSpec> naturalSpecs = {
    MotionScene.playerExpand: SpringSpec(stiffness: 220, damping: 28),
    MotionScene.navSwitch: SpringSpec(stiffness: 340, damping: 34),
    MotionScene.liquidGlass: SpringSpec(stiffness: 300, damping: 30),
    MotionScene.cardExpand: SpringSpec(stiffness: 260, damping: 30),
    MotionScene.buttonFeedback: SpringSpec(stiffness: 500, damping: 40),
    MotionScene.favorite: SpringSpec(stiffness: 380, damping: 26),
    MotionScene.dialog: SpringSpec(stiffness: 280, damping: 30),
    MotionScene.gestureRelease: SpringSpec(stiffness: 280, damping: 32),
  };

  static const Map<MotionScene, SpringSpec> fluidSpecs = {
    MotionScene.playerExpand: SpringSpec(stiffness: 175, damping: 19),
    MotionScene.navSwitch: SpringSpec(stiffness: 250, damping: 21),
    MotionScene.liquidGlass: SpringSpec(stiffness: 220, damping: 19),
    MotionScene.cardExpand: SpringSpec(stiffness: 200, damping: 20),
    MotionScene.buttonFeedback: SpringSpec(stiffness: 360, damping: 25),
    MotionScene.favorite: SpringSpec(stiffness: 290, damping: 17),
    MotionScene.dialog: SpringSpec(stiffness: 210, damping: 20),
    MotionScene.gestureRelease: SpringSpec(stiffness: 210, damping: 20),
  };

  // Native duration baselines (before speedScale / reduceMotion adjustment)
  static const Duration effectsFast = Duration(milliseconds: 220);
  static const Duration effectsDefault = Duration(milliseconds: 300);
  static const Duration pageTransition = Duration(milliseconds: 380);
  static const Duration playerDesktopTransition = Duration(milliseconds: 460);
  static const Duration playerMobileTransition = Duration(milliseconds: 500);
  static const Duration coverCrossfade = Duration(milliseconds: 380);
  static const Duration listEntrance = Duration(milliseconds: 420);
  static const Duration dialogTransition = Duration(milliseconds: 320);
  static const Duration lyricsScroll = Duration(milliseconds: 360);

  /// Returns the effective [SpringSpec] for [scene] under [style] and [speedScale].
  static SpringSpec specFor(
    MotionScene scene, {
    MotionStyle style = MotionStyle.natural,
    double speedScale = 1.0,
    bool reduceMotion = false,
  }) {
    final base = (style == MotionStyle.fluid
        ? fluidSpecs[scene]
        : naturalSpecs[scene])!;
    final scaled = base.scaled(speedScale);
    return reduceMotion ? scaled.criticallyDamped() : scaled;
  }

  /// Creates a [Spring] simulation/curve ready for `PhysicsController` or
  /// implicit physics widgets.
  static Spring springFor(
    MotionScene scene, {
    MotionStyle style = MotionStyle.natural,
    double speedScale = 1.0,
    bool reduceMotion = false,
    double start = 0.0,
    double end = 1.0,
    double initialVelocity = 0.0,
  }) => specFor(
    scene,
    style: style,
    speedScale: speedScale,
    reduceMotion: reduceMotion,
  ).toSpring(
    start: start,
    end: end,
    initialVelocity: initialVelocity,
  );

  /// Scales a native curve duration inversely by [speedScale].
  /// Returns [Duration.zero] when [reduceMotion] is true and [allowZeroWhenReduced] is set.
  static Duration scaleDuration(
    Duration base, {
    double speedScale = 1.0,
    bool reduceMotion = false,
    bool allowZeroWhenReduced = false,
  }) {
    if (reduceMotion) {
      return allowZeroWhenReduced
          ? Duration.zero
          : Duration(milliseconds: math.min(base.inMilliseconds, 120));
    }
    final s = speedScale.clamp(0.5, 2.0);
    final ms = (base.inMilliseconds / s).round().clamp(40, 2000);
    return Duration(milliseconds: ms);
  }
}
