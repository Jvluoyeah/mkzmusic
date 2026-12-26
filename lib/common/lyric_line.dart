/// Core lyric timeline data models kept in `lib/common/` so playback, desktop
/// lyrics, Android system lyrics, and OBS overlay services do not depend on UI.
library;

/// Last timestamp at or before [position]. Before the first cue the player
/// previews line zero, while system surfaces can opt to show the artist.
int lyricIndexAt(
  List<LyricLine> lines,
  Duration position, {
  bool preview = true,
}) {
  var lo = 0, hi = lines.length;
  while (lo < hi) {
    final mid = (lo + hi) ~/ 2;
    if (lines[mid].timestamp <= position) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo == 0 && preview && lines.isNotEmpty ? 0 : lo - 1;
}

class LyricWord {
  final int startMs, durationMs;
  final String text;
  const LyricWord(this.startMs, this.durationMs, this.text);
}

class LyricLine {
  final List<LyricWord> words;
  final String? roman;
  final String text;
  final String? translation;
  final Duration timestamp;

  /// Line-only lyrics have no word boundaries. Sweep across the rendered
  /// line using its cue interval, without changing its source timestamps.
  LyricLine highlightCue(Duration? next, {bool romanized = false}) {
    if (!romanized && words.isNotEmpty) return this;
    if (romanized) {
      final precise = timedRoman;
      if (precise != null) return precise;
    }
    final value = romanized ? roman! : text;
    final start = words.isEmpty
        ? timestamp.inMilliseconds
        : words.first.startMs;
    final end = words.isEmpty
        ? next?.inMilliseconds
        : words.last.startMs + words.last.durationMs;
    final gap = (end ?? start) - start;
    // Avoid stretching the last phrase over an instrumental outro.
    final duration = gap > 0 && gap <= 12000
        ? gap
        : (text.runes.length * 270).clamp(1600, 6500);
    return LyricLine(
      text: value,
      timestamp: timestamp,
      words: [LyricWord(start, duration, value)],
    );
  }

  // Reuse real word intervals only when the romanized tokens map one-to-one.
  LyricLine? get timedRoman {
    final value = roman;
    if (value == null || words.isEmpty) return null;
    final parts = RegExp(r'\S+\s*').allMatches(value.trimLeft()).toList();
    final cues = words.where((word) => word.text.trim().isNotEmpty).toList();
    if (parts.length != cues.length || parts.isEmpty) return null;
    return LyricLine(
      text: value.trimLeft(),
      timestamp: timestamp,
      words: [
        for (final (i, cue) in cues.indexed)
          LyricWord(cue.startMs, cue.durationMs, parts[i][0]!),
      ],
    );
  }

  const LyricLine({
    required this.text,
    required this.timestamp,
    this.translation,
    this.roman,
    this.words = const [],
  });
}
