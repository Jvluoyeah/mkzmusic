/// Keep an explicit selection across default-route changes. During Bluetooth
/// renegotiation the device list may temporarily contain only placeholders.
bool shouldRefreshAudioRoute(
  String selected,
  Iterable<String> devices, {
  bool defaultChanged = false,
}) {
  if (selected == 'auto' || selected.isEmpty) return defaultChanged;
  final concrete = devices.where(
    (id) =>
        id.isNotEmpty &&
        id != 'auto' &&
        id != 'none' &&
        id != 'null' &&
        !id.startsWith('null/'),
  );
  return concrete.isNotEmpty && !concrete.contains(selected);
}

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

/// Returns true when a libmpv log entry signals that audio output initialization
/// failed (for example CoreAudio channel-layout error -50 on newer macOS),
/// which media_kit does not forward on its error stream.
bool isAudioOutputFailureLog(String prefix, String level, String text) {
  final p = prefix.trim().toLowerCase();
  final l = level.trim().toLowerCase();
  final t = text.trim().toLowerCase();
  if (t.isEmpty) return false;
  if (t.contains('could not open/initialize audio device') ||
      t.contains('failed to initialize audio driver') ||
      t.contains('unable to set the input channel layout') ||
      t.contains('unable to set the audio format') ||
      t.contains('failed to open audio device') ||
      t.contains('cannot initialize audio')) {
    return true;
  }
  if ((t.contains('audio unit') || t.contains('audioconverter')) &&
      (t.contains('-50') || t.contains('error') || t.contains('failed'))) {
    return true;
  }
  if (p.startsWith('ao') && (l == 'error' || l == 'fatal')) {
    return true;
  }
  return false;
}

/// Returns true when libmpv's `current-ao` property indicates no audible audio
/// output backend is active while playback is running.
bool isSilentAudioOutputDriver(String currentAo) {
  final normalized = currentAo.trim().toLowerCase();
  return normalized.isEmpty || normalized == 'null' || normalized == 'none';
}

/// Safe macOS libmpv audio properties by fallback stage.
///
/// Stage 0 uses interleaved 32-bit float + stereo to bypass CoreAudio planar
/// (`floatp`) / mono channel-layout `-50` rejections in libmpv 0.36 on newer
/// macOS releases while preserving full 24-bit Master fidelity.
/// Stage 1+ steps down to 48 kHz interleaved 16-bit PCM for hardware or driver
/// combinations that reject 32-bit float or high sample rates.
Map<String, String> macOsMpvAudioProperties({int stage = 0}) {
  if (stage <= 0) {
    return const {
      'audio-format': 'float',
      'audio-channels': 'stereo',
      'audio-samplerate': '0',
      'audio-exclusive': 'no',
      'audio-fallback-to-null': 'no',
      'mute': 'no',
    };
  }
  return const {
    'audio-format': 's16',
    'audio-channels': 'stereo',
    'audio-samplerate': '48000',
    'audio-exclusive': 'no',
    'audio-fallback-to-null': 'no',
    'mute': 'no',
  };
}

/// Picks a concrete hardware audio device name from libmpv's `audio-device-list`
/// when `auto` fails to bind, excluding virtual null/auto placeholders.
String? pickConcreteAudioDeviceName(
  Iterable<({String name, String description})> devices, {
  bool isMacOS = false,
}) {
  final candidates = <({String name, String description})>[];
  for (final d in devices) {
    final name = d.name.trim();
    final lower = name.toLowerCase();
    if (name.isEmpty ||
        lower == 'auto' ||
        lower == 'null' ||
        lower == 'none' ||
        lower.startsWith('null/')) {
      continue;
    }
    candidates.add(d);
  }
  if (candidates.isEmpty) return null;
  if (isMacOS) {
    final coreAudio = candidates
        .where((d) => d.name.toLowerCase().startsWith('coreaudio/'))
        .toList();
    final pool = coreAudio.isNotEmpty ? coreAudio : candidates;
    for (final d in pool) {
      final desc = '${d.name} ${d.description}'.toLowerCase();
      if (!desc.contains('blackhole') &&
          !desc.contains('virtual') &&
          !desc.contains('soundflower') &&
          !desc.contains('teams') &&
          !desc.contains('zoom')) {
        return d.name;
      }
    }
    // A virtual sink may be valid for manual routing, but should never be
    // picked as the automatic fix for silence.
    return null;
  }
  return candidates.first.name;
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
