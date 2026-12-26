import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/desktop_lyrics_service.dart';
import 'package:mikazsukis_playlist/common/lyric_line.dart';

void main() {
  test('computeDesktopLyricProgress follows exact word-level YRC timing', () {
    final line = LyricLine(
      text: '春が灯り',
      timestamp: const Duration(milliseconds: 10000),
      words: const [
        LyricWord(10000, 500, '春'),
        LyricWord(10500, 500, 'が'),
        LyricWord(11000, 1000, '灯'),
        LyricWord(12000, 1000, 'り'),
      ],
    );

    // Before first word starts
    expect(
      computeDesktopLyricProgress(
        line,
        const Duration(milliseconds: 9900),
        nextTimestamp: const Duration(milliseconds: 25000),
      ),
      0.0,
    );

    // First two chars finished at 11000ms -> exactly 50% even though next line
    // is 15 seconds away!
    expect(
      computeDesktopLyricProgress(
        line,
        const Duration(milliseconds: 11000),
        nextTimestamp: const Duration(milliseconds: 25000),
      ),
      closeTo(0.5, 0.001),
    );

    // Halfway through 3rd char (11500ms) -> 62.5%
    expect(
      computeDesktopLyricProgress(
        line,
        const Duration(milliseconds: 11500),
        nextTimestamp: const Duration(milliseconds: 25000),
      ),
      closeTo(0.625, 0.001),
    );

    // Singing ended at 13000ms -> 100% immediately, not stalled during silence.
    expect(
      computeDesktopLyricProgress(
        line,
        const Duration(milliseconds: 13000),
        nextTimestamp: const Duration(milliseconds: 25000),
      ),
      1.0,
    );
  });

  test('computeDesktopLyricProgress weights CJK glyphs wider than ASCII', () {
    final line = LyricLine(
      text: 'ab春',
      timestamp: const Duration(milliseconds: 1000),
      words: const [
        LyricWord(1000, 500, 'ab'),
        LyricWord(1500, 500, '春'),
      ],
    );

    // 'ab' (1+1 = 2.0) and '春' (2.0) have equal visual width.
    expect(
      computeDesktopLyricProgress(line, const Duration(milliseconds: 1500)),
      closeTo(0.5, 0.001),
    );
  });

  test('computeDesktopLyricProgress caps plain LRC over long instrumental gaps', () {
    final line = LyricLine(
      text: '短句歌词',
      timestamp: const Duration(milliseconds: 10000),
    );

    // Normal 4s gap uses actual interval.
    expect(
      computeDesktopLyricProgress(
        line,
        const Duration(milliseconds: 12000),
        nextTimestamp: const Duration(milliseconds: 14000),
      ),
      closeTo(0.5, 0.001),
    );

    // 25s instrumental gap uses estimated singing span (~1600ms) instead of 25s.
    final p = computeDesktopLyricProgress(
      line,
      const Duration(milliseconds: 12000),
      nextTimestamp: const Duration(milliseconds: 35000),
    );
    expect(p, 1.0);
  });
}
