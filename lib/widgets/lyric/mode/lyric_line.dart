/// Last timestamp at or before position. Before the first cue the player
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

class LyricLine {
  final String text;
  final String? translation;
  final Duration timestamp;

  const LyricLine({
    required this.text,
    required this.timestamp,
    this.translation,
  });
}
