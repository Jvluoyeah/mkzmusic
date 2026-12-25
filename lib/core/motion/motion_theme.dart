import 'package:flutter/widgets.dart';
import 'package:flutter_physics/flutter_physics.dart';

import 'motion_curves.dart';
import 'motion_presets.dart';
import 'motion_settings.dart';
import 'motion_style.dart';

/// Resolved motion configuration for the current subtree, combining user
/// [MotionSettings] with the platform's accessibility reduce-motion signal.
class MotionThemeData {
  final MotionSettings settings;
  final bool systemReduceMotion;

  const MotionThemeData({
    this.settings = const MotionSettings(),
    this.systemReduceMotion = false,
  });

  MotionStyle get style => settings.style;
  double get speedScale => settings.speedScale;
  bool get isFluid => settings.style == MotionStyle.fluid;
  bool get lyricsTransitionEnabled => settings.lyricsTransitionEnabled;
  bool get gesturePhysicsEnabled =>
      settings.gesturePhysicsEnabled && !isReduced;

  bool get isReduced => switch (settings.reduceMotion) {
    ReduceMotionMode.on => true,
    ReduceMotionMode.off => false,
    ReduceMotionMode.system => systemReduceMotion,
  };

  /// Returns the effective [SpringSpec] for [scene].
  SpringSpec spec(MotionScene scene) => MotionPresets.specFor(
    scene,
    style: settings.style,
    speedScale: settings.speedScale,
    reduceMotion: isReduced,
  );

  /// Returns a [Spring] simulation/curve configured for [scene].
  Spring spring(
    MotionScene scene, {
    double start = 0.0,
    double end = 1.0,
    double initialVelocity = 0.0,
  }) => MotionPresets.springFor(
    scene,
    style: settings.style,
    speedScale: settings.speedScale,
    reduceMotion: isReduced,
    start: start,
    end: end,
    initialVelocity: initialVelocity,
  );

  /// Returns a [Physics] suitable for `flutter_physics` implicit widgets:
  /// spring simulation in normal mode, non-overshooting [MotionCurves.effects]
  /// when reduced motion is active.
  Physics physics(MotionScene scene) =>
      isReduced ? MotionCurves.effects : spring(scene);

  /// Scales a native UI animation duration by [speedScale] and [isReduced].
  /// Never use this for audio playback or karaoke lyric timing.
  Duration duration(
    Duration base, {
    bool allowZeroWhenReduced = false,
  }) => MotionPresets.scaleDuration(
    base,
    speedScale: settings.speedScale,
    reduceMotion: isReduced,
    allowZeroWhenReduced: allowZeroWhenReduced,
  );

  Duration get effectsFast => duration(MotionPresets.effectsFast);
  Duration get effectsDefault => duration(MotionPresets.effectsDefault);
  Duration get pageTransition => duration(
    MotionPresets.pageTransition,
    allowZeroWhenReduced: true,
  );
  Duration get playerDesktopTransition => duration(
    MotionPresets.playerDesktopTransition,
    allowZeroWhenReduced: true,
  );
  Duration get playerMobileTransition => duration(
    MotionPresets.playerMobileTransition,
    allowZeroWhenReduced: true,
  );
  Duration get coverCrossfade => duration(MotionPresets.coverCrossfade);
  Duration get listEntrance => duration(
    MotionPresets.listEntrance,
    allowZeroWhenReduced: true,
  );
  Duration get dialogTransition => duration(
    MotionPresets.dialogTransition,
    allowZeroWhenReduced: true,
  );

  /// Lyrics scroll duration is decoupled from global [speedScale] so song
  /// readability and audio sync stay deterministic.
  Duration get lyricsScrollDuration => (!lyricsTransitionEnabled || isReduced)
      ? Duration.zero
      : MotionPresets.lyricsScroll;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MotionThemeData &&
        other.settings == settings &&
        other.systemReduceMotion == systemReduceMotion;
  }

  @override
  int get hashCode => Object.hash(settings, systemReduceMotion);
}

/// Provides [MotionThemeData] down the widget tree without forcing business
/// widgets to depend directly on Riverpod or `flutter_physics`.
class MotionTheme extends InheritedWidget {
  final MotionThemeData data;

  const MotionTheme({
    super.key,
    required this.data,
    required super.child,
  });

  static MotionThemeData of(BuildContext context) {
    final inherited = context.dependOnInheritedWidgetOfExactType<MotionTheme>();
    if (inherited != null) return inherited.data;
    final sysReduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return MotionThemeData(
      settings: MotionNotifier.current,
      systemReduceMotion: sysReduce,
    );
  }

  static MotionThemeData maybeOf(BuildContext context) {
    final inherited =
        context.getInheritedWidgetOfExactType<MotionTheme>();
    if (inherited != null) return inherited.data;
    final sysReduce =
        context
            .getInheritedWidgetOfExactType<MediaQuery>()
            ?.data
            .disableAnimations ??
        false;
    return MotionThemeData(
      settings: MotionNotifier.current,
      systemReduceMotion: sysReduce,
    );
  }

  @override
  bool updateShouldNotify(covariant MotionTheme oldWidget) =>
      oldWidget.data != data;
}
