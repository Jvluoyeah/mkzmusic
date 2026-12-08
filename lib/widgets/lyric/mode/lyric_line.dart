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
