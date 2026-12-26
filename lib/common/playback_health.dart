/// Returns true when a network audio stream fires `completed` far before its
/// known duration — indicating a premature CDN drop/EOF rather than a natural
/// end of track.
bool isPrematureStreamEnd({
  required bool isLocalFile,
  required Duration position,
  required Duration duration,
  required int recoveryAttempts,
}) {
  if (isLocalFile || recoveryAttempts >= 2) return false;
  if (duration < const Duration(seconds: 15)) return false;
  if (position <= const Duration(seconds: 1)) return false;
  return position < duration - const Duration(seconds: 8);
}

/// Returns true when a low-level engine error string indicates a hard failure
/// (expired CDN link, HTTP error, socket drop, decode error) that should never
/// be dismissed as a benign warning.
bool isFatalMediaError(String rawError) {
  final lower = rawError.toLowerCase();
  return RegExp(
    r'\b(403|404|410|416|500|502|503|504)\b|'
    r'timed?\s*out|connection\s+reset|broken\s+pipe|failed\s+to\s+open|'
    r'end\s+of\s+file|premature_eof|stalled|http\s+error|invalid\s+data|'
    r'no\s+route|name\s+resolution|could\s+not\s+open',
  ).hasMatch(lower);
}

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
  Duration? _bufferHighWater;
  Duration? _lastFill;
  final _underruns = <Duration>[];
  bool _counted = false;
  bool get frequentUnderruns => _underruns.length >= 3;
  int attempts = 0;

  void reset({bool newTrack = false}) {
    _previous = _lastMove = _stableSince = null;
    _bufferHighWater = _lastFill = null;
    _underruns.clear();
    _counted = false;
    if (newTrack) attempts = 0;
  }

  bool stalled(
    Duration now,
    Duration position,
    Duration buffered, {
    bool mobileBuffering = false,
    bool canReduceQuality = false,
  }) {
    final previous = _previous;
    _previous = position;
    if (previous == null || position != previous) {
      if (previous == null ||
          position < previous ||
          position - previous > const Duration(seconds: 5)) {
        _stableSince = now;
      }
      _lastMove = now;
      _bufferHighWater = buffered;
      _lastFill = now;
      _counted = false;
      _stableSince ??= now;
      if (now - _stableSince! >= const Duration(seconds: 16)) attempts = 0;
      return false;
    }
    _stableSince = null;
    if (mobileBuffering) {
      final stopped = now - _lastMove!;
      if (buffered > _bufferHighWater!) {
        _bufferHighWater = buffered;
        _lastFill = now;
      }
      // Count separate interruptions, not repeated samples of the same one.
      _underruns.removeWhere((t) => now - t > const Duration(minutes: 1));
      if (!_counted &&
          stopped >= const Duration(seconds: 4) &&
          buffered <= position + const Duration(seconds: 2)) {
        _counted = true;
        _underruns.add(now);
      }
      if (canReduceQuality && frequentUnderruns && _counted) return true;
      // Don't discard a slow refill just as it reaches the restart threshold.
      return stopped >= const Duration(seconds: 18) ||
          now - _lastFill! >= const Duration(seconds: 8);
    }
    final limit = buffered > position + const Duration(seconds: 2) ? 8 : 14;
    return now - _lastMove! >= Duration(seconds: limit);
  }
}
