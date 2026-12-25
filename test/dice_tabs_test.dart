import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/playback_session_store.dart';
import 'package:mikazsukis_playlist/pages/play/desktop_play_page.dart';
import 'package:mikazsukis_playlist/widgets/apple_now_playing_backdrop.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'dice pins current entry and disables per-track random selection',
    () async {
      SharedPreferences.setMockInitialValues({});
      final h = MikazsukiMusicHandler.withoutAudio(PlaybackSessionStore());
      final songs = [
        for (final id in ['a', 'b', 'b', 'c', 'd'])
          MediaItem(id: id, title: id),
      ];
      h.queue.add(songs);
      await h.reorderQueue(0, 4);
      await h.setShuffleEnabled(true);
      final emittedDice = <bool>[];
      var lastDice = h.diceEnabled;
      final sub = h.playbackState.stream.distinct((a, b) {
        final curDice = h.diceEnabled;
        final same =
            a.repeatMode == b.repeatMode &&
            a.shuffleMode == b.shuffleMode &&
            curDice == lastDice;
        lastDice = curDice;
        return same;
      }).listen((_) => emittedDice.add(h.diceEnabled));
      addTearDown(sub.cancel);
      await h.rollDice();
      expect(h.diceEnabled, isTrue);
      expect(h.currentIndex, 0);
      expect(h.queue.value.first, same(songs.first));
      expect(h.queue.value, unorderedEquals(songs));
      expect(h.playbackState.value.shuffleMode, AudioServiceShuffleMode.none);
      expect(h.playbackState.value.repeatMode, AudioServiceRepeatMode.all);
      final first = h.queue.value;
      await h.rollDice();
      expect(h.queue.value, isNot(same(first)));
      final second = h.queue.value;
      await h.changeLoopMode();
      expect(h.diceEnabled, isFalse);
      expect(h.queue.value, same(second));
      await Future<void>.delayed(Duration.zero);
      expect(emittedDice, containsAllInOrder([true, false]));
      h.roomControl = (_) {};
      await h.rollDice();
      expect(h.queue.value, same(second));
    },
  );

  testWidgets('immersive tabs stay readable on bright artwork', (tester) async {
    final controller = PageController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppleNowPlayingTheme(Colors.blue),
        home: Column(
          children: [
            MobilePlayerTabs(
              controller: controller,
              immersive: true,
              onSelect: controller.jumpToPage,
            ),
            Expanded(
              child: PageView(
                controller: controller,
                children: const [SizedBox(), SizedBox()],
              ),
            ),
          ],
        ),
      ),
    );
    final tabs = find.byType(MobilePlayerTabs);
    final material = tester.widget<Material>(
      find.descendant(of: tabs, matching: find.byType(Material)),
    );
    expect(material.borderRadius, isNull);
    expect(material.shape, isNull);
    final base = material.color!;
    final pill =
        tester
                .widgetList<DecoratedBox>(
                  find.descendant(
                    of: tabs,
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .last
                .decoration
            as BoxDecoration;
    final bg = Color.alphaBlend(base, Colors.white);
    for (final selected in ['封面', '歌词']) {
      await tester.tap(find.text(selected));
      await tester.pumpAndSettle();
      for (final label in ['封面', '歌词']) {
        final color = tester.widget<Text>(find.text(label)).style!.color!;
        final surface = label == selected
            ? Color.alphaBlend(pill.color!, bg)
            : bg;
        expect(
          (Color.alphaBlend(color, surface).computeLuminance() + .05) /
              (surface.computeLuminance() + .05),
          greaterThan(4.5),
        );
        expect(color == Colors.white, label == selected);
      }
    }
  });
}
