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
