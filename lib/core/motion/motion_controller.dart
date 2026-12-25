import 'package:flutter/animation.dart';
import 'package:flutter_physics/flutter_physics.dart';

import 'motion_curves.dart';
import 'motion_presets.dart';
import 'motion_style.dart';
import 'motion_theme.dart';

/// Unified physics-backed animation controller encapsulating `flutter_physics`'s
/// [PhysicsController].
///
/// Key guarantees:
/// - Preserves live velocity when interrupted mid-flight (`animateTo`).
/// - Accepts gesture release velocity (`velocityOverride`) for natural inertia.
/// - Stops cleanly at spring tolerance with zero background idle tickers.
/// - Respects [MotionThemeData.isReduced] automatically.
class MotionController {
  final PhysicsController _controller;

  MotionController({
    required TickerProvider vsync,
    double value = 0.0,
    double lowerBound = 0.0,
    double upperBound = 1.0,
    MotionScene initialScene = MotionScene.cardExpand,
    String? debugLabel,
  }) : _controller = PhysicsController(
         vsync: vsync,
         value: value,
         lowerBound: lowerBound,
         upperBound: upperBound,
         defaultPhysics: MotionPresets.springFor(initialScene),
         debugLabel: debugLabel,
       );

  MotionController.unbounded({
    required TickerProvider vsync,
    double value = 0.0,
    MotionScene initialScene = MotionScene.gestureRelease,
    String? debugLabel,
  }) : _controller = PhysicsController.unbounded(
         vsync: vsync,
         value: value,
         defaultPhysics: MotionPresets.springFor(initialScene),
         debugLabel: debugLabel,
       );

  /// Exposes the underlying [Animation<double>] for `AnimatedBuilder`,
  /// `ListenableBuilder`, or transition widgets.
  Animation<double> get animation => _controller;

  double get value => _controller.value;
  set value(double v) => _controller.value = v;

  double get velocity => _controller.velocity;
  bool get isAnimating => _controller.isAnimating;
  bool get isCompleted => _controller.isCompleted;
  bool get isDismissed => _controller.isDismissed;

  void addListener(VoidCallback listener) => _controller.addListener(listener);
  void removeListener(VoidCallback listener) =>
      _controller.removeListener(listener);
  void addStatusListener(AnimationStatusListener listener) =>
      _controller.addStatusListener(listener);
  void removeStatusListener(AnimationStatusListener listener) =>
      _controller.removeStatusListener(listener);

  /// Jumps immediately to [target] and halts any running simulation.
  void jumpTo(double target) {
    _controller.stop();
    _controller.value = target;
  }

  /// Halts the active simulation and returns the velocity at stop time.
  double stop({bool canceled = true}) => _controller.stop(canceled: canceled);

  /// Animates to [target] using the scene's tuned spring from [theme].
  ///
  /// When [velocityOverride] is null, the controller automatically inherits its
  /// current velocity if interrupted mid-flight.
  TickerFuture animateTo(
    double target, {
    required MotionScene scene,
    required MotionThemeData theme,
    double? velocityOverride,
  }) {
    if (theme.isReduced) {
      if ((value - target).abs() < 1e-4) {
        jumpTo(target);
        return TickerFuture.complete();
      }
      return _controller.animateTo(
        target,
        duration: theme.effectsFast,
        physics: MotionCurves.effects,
      );
    }
    return _controller.animateTo(
      target,
      physics: theme.spring(scene),
      velocityOverride: velocityOverride,
    );
  }

  /// Animates with an explicit native [curve] and [duration] (for bounded
  /// effects like opacity or color fades).
  TickerFuture animateWithCurve(
    double target, {
    required Duration duration,
    Curve curve = MotionCurves.effects,
  }) {
    if (duration == Duration.zero) {
      jumpTo(target);
      return TickerFuture.complete();
    }
    return _controller.animateTo(
      target,
      duration: duration,
      physics: curve,
    );
  }

  void dispose() {
    _controller.dispose();
  }
}
