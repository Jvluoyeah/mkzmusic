import 'dart:async';

/// Keeps the listener's volume independent from transient playback gain.
class AudioFader {
  AudioFader(this._write);

  final Future<void> Function(double) _write;
  Future<void> _pending = Future.value();
  int _revision = 0;
  double _gain = 0;
  double _volume = 80;
  bool _ducked = false;
  bool _fadingIn = false;
  bool enabled = true;

  double get gain => _gain;
  bool get isFadingIn => _fadingIn;

  Future<void> setVolume(double volume) {
    _volume = volume.clamp(0, 100);
    return _sync();
  }

  Future<void> duck(bool value) {
    _ducked = value;
    return _sync();
  }

  Future<void> sync() => _sync();

  // Serialize platform writes. Read the latest values when the driver is ready.
  Future<void> _sync() {
    final next = _pending.then(
      (_) => _write(_volume * _gain * (_ducked ? .3 : 1)),
    );
    _pending = next.catchError((Object _) {});
    return next;
  }

  void cancel() {
    _revision++;
    _fadingIn = false;
  }

  Future<bool> fade(bool audible, {Duration? duration}) async {
    final revision = ++_revision;
    _fadingIn = audible;
    final start = _gain;
    final target = audible ? 1.0 : 0.0;
    final span = duration ?? Duration(milliseconds: audible ? 320 : 180);
    final micros = (span.inMicroseconds * (target - start).abs()).round();
    final clock = Stopwatch()..start();
    try {
      while (revision == _revision) {
        final t = !enabled || micros <= 0 || _volume == 0
            ? 1.0
            : (clock.elapsedMicroseconds / micros).clamp(0.0, 1.0);
        final smooth = t * t * (3 - 2 * t);
        _gain = start + (target - start) * smooth;
        await _sync();
        if (revision != _revision) return false;
        if (t >= 1) return true;
        await Future<void>.delayed(const Duration(milliseconds: 12));
      }
      return false;
    } finally {
      if (revision == _revision) {
        _fadingIn = false;
      }
    }
  }
}

/// Tracks listener volume and exact pre-mute level so toggling mute twice
/// always returns to the previous level instead of jumping to a loud default.
class MuteMemory {
  MuteMemory({double initialVolume = 80.0, double fallbackVolume = 50.0})
      : _volume = initialVolume.clamp(0.0, 100.0),
        _fallbackVolume = fallbackVolume.clamp(1.0, 100.0),
        _beforeMute = initialVolume > 0
            ? initialVolume.clamp(0.0, 100.0)
            : fallbackVolume.clamp(1.0, 100.0);

  final double _fallbackVolume;
  double _volume;
  double _beforeMute;

  double get volume => _volume;
  double get volumeBeforeMute => _beforeMute;
  bool get isMuted => _volume <= 0.0;

  void restoreFromPrefs({
    double? savedVolume,
    double? savedBeforeMute,
  }) {
    _volume = (savedVolume ?? 80.0).clamp(0.0, 100.0);
    if (savedBeforeMute != null && savedBeforeMute > 0) {
      _beforeMute = savedBeforeMute.clamp(0.0, 100.0);
    } else if (_volume > 0) {
      _beforeMute = _volume;
    } else {
      _beforeMute = _fallbackVolume;
    }
  }

  /// Updates current volume (e.g. from slider drag or shortcut) while
  /// remembering non-trivial audible levels (`>= 1.0`) for future unmute.
  double setVolume(double next) {
    final clamped = next.clamp(0.0, 100.0);
    _volume = clamped;
    if (clamped >= 1.0) {
      _beforeMute = clamped;
    }
    return clamped;
  }

  /// Toggles between muted (`0.0`) and the exact volume prior to muting.
  double toggleMute() {
    if (_volume > 0) {
      _beforeMute = _volume;
      _volume = 0.0;
      return 0.0;
    }
    final restored = _beforeMute > 0 ? _beforeMute : _fallbackVolume;
    _volume = restored.clamp(0.0, 100.0);
    return _volume;
  }
}
