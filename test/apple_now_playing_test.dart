import 'package:mikazsukis_playlist/widgets/lyric/apple_words.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/pages/play/desktop_play_page.dart';
import 'package:mikazsukis_playlist/widgets/apple_now_playing_backdrop.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('appleNowPlaying defaults to true and persists toggle', () async {
    SharedPreferences.setMockInitialValues({});
    await AppearanceNotifier.ensureInitialized();
    final initial = AppearanceNotifier.loadInitialState();
    expect(initial.appleNowPlaying, isTrue);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(appearanceProvider.notifier);
    expect(container.read(appearanceProvider).appleNowPlaying, isTrue);

    await notifier.setAppleNowPlaying(false);
    expect(container.read(appearanceProvider).appleNowPlaying, isFalse);

    final reloadedFalse = AppearanceNotifier.loadInitialState();
    expect(reloadedFalse.appleNowPlaying, isFalse);

    await notifier.setAppleNowPlaying(true);
    expect(container.read(appearanceProvider).appleNowPlaying, isTrue);

    final reloadedTrue = AppearanceNotifier.loadInitialState();
    expect(reloadedTrue.appleNowPlaying, isTrue);

    expect(initial.showHotArtists, isFalse);
    expect(container.read(appearanceProvider).showHotArtists, isFalse);
    await notifier.setShowHotArtists(true);
    expect(container.read(appearanceProvider).showHotArtists, isTrue);
    expect(AppearanceNotifier.loadInitialState().showHotArtists, isTrue);
    await notifier.setShowHotArtists(false);
    expect(AppearanceNotifier.loadInitialState().showHotArtists, isFalse);
  });

  test('buildAppleNowPlayingTheme produces dark theme with white primary', () {
    final theme = buildAppleNowPlayingTheme(const Color(0xff1db954));
    expect(theme.brightness, Brightness.dark);
    expect(theme.colorScheme.primary, Colors.white);
  });

  testWidgets('AppleFluidBackdrop renders cleanly when paused and playing', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppleFluidBackdrop(
            artUrl: '',
            accentColor: Color(0xff1db954),
            isPlaying: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppleFluidBackdrop), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppleFluidBackdrop(
            artUrl: '',
            accentColor: Color(0xff1db954),
            isPlaying: true,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(AppleFluidBackdrop), findsOneWidget);
  });

  testWidgets(
    'LyricMotion applies depth-of-field blur only to inactive lines in appleStyle',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                LyricMotion(
                  active: true,
                  large: true,
                  base: 18,
                  appleStyle: true,
                  distance: 0,
                  effects: const {},
                  text: 'Active lyric line',
                  onTap: () {},
                ),
                LyricMotion(
                  active: false,
                  large: true,
                  base: 18,
                  appleStyle: true,
                  distance: 2,
                  effects: const {},
                  text: 'Inactive distant line',
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Active lyric line'), findsOneWidget);
      expect(find.text('Inactive distant line'), findsOneWidget);
      final enabledBlurs = tester
          .widgetList<ImageFiltered>(find.byType(ImageFiltered))
          .where((w) => w.enabled);
      expect(enabledBlurs.length, 1);
    },
  );
  testWidgets('未唱部分比相邻歌词亮，远处继续减弱，浏览时去掉模糊', (tester) async {
    Widget sample(bool browsing) => MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            for (final distance in [1, 2, 5])
              LyricMotion(
                active: false,
                large: true,
                appleStyle: true,
                browsing: browsing,
                distance: distance,
                base: 26,
                effects: const {},
                text: '第$distance行',
                onTap: () {},
              ),
          ],
        ),
      ),
    );
    double alpha(int distance) => DefaultTextStyle.of(
      tester.element(find.text('第$distance行')),
    ).style.color!.a;
    await tester.pumpWidget(sample(false));
    expect(AppleWords.unsungColor.a, lessThan(1.0));
    expect(AppleWords.unsungColor.a - alpha(1), greaterThan(.2));
    expect(alpha(1), greaterThan(alpha(2)));
    expect(alpha(2), greaterThan(alpha(5)));
    expect(
      tester
          .widgetList<ImageFiltered>(find.byType(ImageFiltered))
          .where((w) => w.enabled)
          .length,
      3,
    );
    await tester.pumpWidget(sample(true));
    expect(
      tester
          .widgetList<ImageFiltered>(find.byType(ImageFiltered))
          .where((w) => w.enabled)
          .length,
      0,
    );
    expect(alpha(1), lessThan(AppleWords.unsungColor.a));
  });
}
