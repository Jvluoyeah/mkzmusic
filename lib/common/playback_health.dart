/// Give a switching network time to return before requesting another URL.
Future<bool> waitForAudioNetwork({
  required Future<bool> Function() connected,
  required bool Function() stillCurrent,
}) async {
  for (var i = 0; i < 12 && stillCurrent(); i++) {
    try {
      if (await connected().timeout(const Duration(milliseconds: 800))) break;
    } catch (_) {
      // A missing connectivity plugin must not prevent playback.
      break;
    }
    await Future<void>.delayed(const Duration(seconds: 1));
  }
  return stillCurrent();
}

/// Sample once every two seconds while a stream is meant to advance.
/// Use a monotonic clock, not wall time or the projected MediaSession position.
class PlaybackHealth {
  Duration? _previous;
  Duration? _lastMove;
  Duration? _stableSince;
  int attempts = 0;

  void reset({bool newTrack = false}) {
    _previous = _lastMove = _stableSince = null;
    if (newTrack) attempts = 0;
  }

  bool stalled(Duration now, Duration position, Duration buffered) {
    final previous = _previous;
    _previous = position;
    if (previous == null || position != previous) {
      if (previous == null ||
          position < previous ||
          position - previous > const Duration(seconds: 5)) {
        _stableSince = now;
      }
      _lastMove = now;
      _stableSince ??= now;
      if (now - _stableSince! >= const Duration(seconds: 16)) attempts = 0;
      return false;
    }
    _stableSince = null;
    final limit = buffered > position + const Duration(seconds: 2) ? 8 : 14;
    return now - _lastMove! >= Duration(seconds: limit);
  }
}
