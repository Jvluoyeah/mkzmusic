import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion_style.dart';

/// Persisted global motion preferences.
class MotionSettings {
  final MotionStyle style;
  final double speedScale;
  final ReduceMotionMode reduceMotion;
  final bool lyricsTransitionEnabled;
  final bool gesturePhysicsEnabled;

  const MotionSettings({
    this.style = MotionStyle.natural,
    this.speedScale = 1.0,
    this.reduceMotion = ReduceMotionMode.system,
    this.lyricsTransitionEnabled = true,
    this.gesturePhysicsEnabled = true,
  });

  MotionSettings copyWith({
    MotionStyle? style,
    double? speedScale,
    ReduceMotionMode? reduceMotion,
    bool? lyricsTransitionEnabled,
    bool? gesturePhysicsEnabled,
  }) {
    return MotionSettings(
      style: style ?? this.style,
      speedScale: (speedScale ?? this.speedScale).clamp(0.5, 2.0),
      reduceMotion: reduceMotion ?? this.reduceMotion,
      lyricsTransitionEnabled:
          lyricsTransitionEnabled ?? this.lyricsTransitionEnabled,
      gesturePhysicsEnabled:
          gesturePhysicsEnabled ?? this.gesturePhysicsEnabled,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MotionSettings &&
        other.style == style &&
        other.speedScale == speedScale &&
        other.reduceMotion == reduceMotion &&
        other.lyricsTransitionEnabled == lyricsTransitionEnabled &&
        other.gesturePhysicsEnabled == gesturePhysicsEnabled;
  }

  @override
  int get hashCode => Object.hash(
    style,
    speedScale,
    reduceMotion,
    lyricsTransitionEnabled,
    gesturePhysicsEnabled,
  );
}

class MotionNotifier extends Notifier<MotionSettings> {
  static const _keyStyle = 'motion_style';
  static const _keySpeed = 'motion_speed_scale';
  static const _keyReduce = 'motion_reduce_mode';
  static const _keyLyricsTransition = 'motion_lyrics_transition';
  static const _keyGesturePhysics = 'motion_gesture_physics';

  static MotionSettings _initial = const MotionSettings();
  static bool _initialized = false;

  static MotionSettings get current => _initial;

  static Future<void> ensureInitialized() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final speed = (prefs.getDouble(_keySpeed) ?? 1.0).clamp(0.5, 2.0);
      _initial = MotionSettings(
        style: MotionStyle.fromId(prefs.getString(_keyStyle)),
        speedScale: double.parse(speed.toStringAsFixed(1)),
        reduceMotion: ReduceMotionMode.fromId(prefs.getString(_keyReduce)),
        lyricsTransitionEnabled: prefs.getBool(_keyLyricsTransition) ?? true,
        gesturePhysicsEnabled: prefs.getBool(_keyGesturePhysics) ?? true,
      );
      _initialized = true;
    } catch (_) {
      _initial = const MotionSettings();
    }
  }

  /// Resets cached bootstrap state (for isolated unit/widget tests).
  static void resetForTest([MotionSettings initial = const MotionSettings()]) {
    _initial = initial;
    _initialized = false;
  }

  @override
  MotionSettings build() => _initial;

  Future<void> setStyle(MotionStyle style) async {
    if (state.style == style) return;
    state = state.copyWith(style: style);
    _initial = state;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyStyle, style.id);
  }

  Future<void> setSpeedScale(double speed) async {
    final clamped = double.parse(speed.clamp(0.5, 2.0).toStringAsFixed(1));
    if (state.speedScale == clamped) return;
    state = state.copyWith(speedScale: clamped);
    _initial = state;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keySpeed, clamped);
  }

  Future<void> setReduceMotion(ReduceMotionMode mode) async {
    if (state.reduceMotion == mode) return;
    state = state.copyWith(reduceMotion: mode);
    _initial = state;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyReduce, mode.id);
  }

  Future<void> setLyricsTransitionEnabled(bool enabled) async {
    if (state.lyricsTransitionEnabled == enabled) return;
    state = state.copyWith(lyricsTransitionEnabled: enabled);
    _initial = state;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyLyricsTransition, enabled);
  }

  Future<void> setGesturePhysicsEnabled(bool enabled) async {
    if (state.gesturePhysicsEnabled == enabled) return;
    state = state.copyWith(gesturePhysicsEnabled: enabled);
    _initial = state;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyGesturePhysics, enabled);
  }

  Future<void> resetDefaults() async {
    state = const MotionSettings();
    _initial = state;
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.remove(_keyStyle),
      prefs.remove(_keySpeed),
      prefs.remove(_keyReduce),
      prefs.remove(_keyLyricsTransition),
      prefs.remove(_keyGesturePhysics),
    ]);
  }
}

final motionProvider = NotifierProvider<MotionNotifier, MotionSettings>(
  MotionNotifier.new,
);
