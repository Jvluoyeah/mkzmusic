import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/desktop_lyrics_service.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/widgets/lyric_color_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppearanceNotifier.ensureInitialized();
  });

  setUp(() async {
    await (await SharedPreferences.getInstance()).clear();
  });

  test('follow_theme tracks app seed while preset stays independent', () async {
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    final notifier = scope.read(appearanceProvider.notifier);

    final initial = scope.read(appearanceProvider);
    expect(initial.lyricColorPresetId, kLyricColorFollowTheme);
    final greenResolved = initial.resolveLyricColors(const Color(0xFF1ED760));
    final redResolved = initial.resolveLyricColors(const Color(0xFFE60026));
    expect(greenResolved.isFollowTheme, isTrue);
    expect(greenResolved.playedStart, isNot(equals(redResolved.playedStart)));
    expect(greenResolved.unplayedStart, kDefaultLyricUnplayedArgb);

    await notifier.setLyricColorPreset('vibrant_purple');
    final presetState = scope.read(appearanceProvider);
    expect(presetState.lyricColorPresetId, 'vibrant_purple');
    expect(presetState.lyricColorPresetName, '活力紫');
    final purpleOnGreen = presetState.resolveLyricColors(
      const Color(0xFF1ED760),
    );
    final purpleOnRed = presetState.resolveLyricColors(const Color(0xFFE60026));
    expect(purpleOnGreen.isFollowTheme, isFalse);
    expect(purpleOnGreen, equals(purpleOnRed));
    expect(purpleOnGreen.hasPlayedGradient, isTrue);
    expect(purpleOnGreen.hasUnplayedGradient, isTrue);
    expect(purpleOnGreen.gradientVertical, isTrue);

    // Cold-start reload preserves preset and concrete stops.
    final reloaded = AppearanceNotifier.loadInitialState();
    expect(reloaded.lyricColorPresetId, 'vibrant_purple');
    expect(reloaded.lyricPlayedStart, 0xFFEDE5FF);
    expect(reloaded.lyricPlayedEnd, 0xFF9B72FF);
    expect(reloaded.lyricUnplayedStart, 0xFFF9FAFF);
    expect(reloaded.lyricUnplayedEnd, 0xFFD9DFF2);
    expect(reloaded.lyricGradientVertical, isTrue);
  });

  test('customizing from follow_theme snapshots untouched side and persists', () async {
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    final notifier = scope.read(appearanceProvider.notifier);

    await notifier.setLyricCustomColors(
      themeSeedSnapshot: const Color(0xFF2563EB),
      playedStart: 0xFFFF3366,
      playedEnd: 0xFFFFCC00,
      playedGradient: true,
      gradientVertical: false,
    );
    final custom = scope.read(appearanceProvider);
    expect(custom.lyricColorPresetId, kLyricColorCustom);
    expect(custom.lyricColorPresetName, '自定义');
    final resolved = custom.resolveLyricColors(const Color(0xFF1ED760));
    expect(resolved.isFollowTheme, isFalse);
    expect(resolved.playedStart, 0xFFFF3366);
    expect(resolved.playedEnd, 0xFFFFCC00);
    expect(resolved.unplayedStart, kDefaultLyricUnplayedArgb);
    expect(resolved.unplayedEnd, kDefaultLyricUnplayedArgb);
    expect(resolved.hasUnplayedGradient, isFalse);
    expect(resolved.gradientVertical, isFalse);

    final reloaded = AppearanceNotifier.loadInitialState();
    expect(reloaded.lyricColorPresetId, kLyricColorCustom);
    expect(reloaded.lyricPlayedStart, 0xFFFF3366);
    expect(reloaded.lyricPlayedEnd, 0xFFFFCC00);
    expect(reloaded.lyricPlayedGradient, isTrue);
    expect(reloaded.lyricUnplayedGradient, isFalse);
    expect(reloaded.lyricGradientVertical, isFalse);
  });

  testWidgets(
    'LyricColorPicker selects presets, edits played/unplayed hex & gradient, and previews',
    (tester) async {
      final scope = ProviderContainer();
      addTearDown(scope.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(16),
                child: LyricColorPicker(),
              ),
            ),
          ),
        ),
      );

      expect(find.text('更改配色方案'), findsOneWidget);
      expect(find.text('跟随应用主题色'), findsOneWidget);
      expect(find.text('预览'), findsOneWidget);
      final previewTexts = find.text('春が灯り · 当春光点亮');
      expect(previewTexts, findsNWidgets(3));
      // Outline, unplayed and played sweep layers must share exact bounds.
      final baseRect = tester.getRect(previewTexts.at(0));
      expect(tester.getRect(previewTexts.at(1)), baseRect);
      expect(tester.getRect(previewTexts.at(2)), baseRect);

      // Select preset from menu
      await tester.tap(find.byKey(const ValueKey('lyric-color-preset-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('活力紫').last);
      await tester.pumpAndSettle();

      expect(scope.read(appearanceProvider).lyricColorPresetId, 'vibrant_purple');
      expect(find.text('独立配色 · 不受主题影响'), findsOneWidget);

      // Open played color studio and edit HEX code
      await tester.tap(find.byKey(const ValueKey('lyric-color-played-btn')));
      await tester.pumpAndSettle();
      expect(find.text('已播放歌词颜色'), findsOneWidget);

      await tester.tap(find.text('纯色'));
      await tester.pumpAndSettle();
      expect(scope.read(appearanceProvider).lyricPlayedGradient, isFalse);
      expect(scope.read(appearanceProvider).lyricColorPresetId, kLyricColorCustom);

      await tester.enterText(find.byType(TextField).first, '#FF3366');
      await tester.pumpAndSettle();
      expect(scope.read(appearanceProvider).lyricPlayedStart, 0xFFFF3366);
      expect(scope.read(appearanceProvider).lyricPlayedEnd, 0xFFFF3366);

      // Switch to unplayed studio, enable gradient, flip direction & swap stops
      await tester.tap(find.byKey(const ValueKey('lyric-color-unplayed-btn')));
      await tester.pumpAndSettle();
      expect(find.text('未播放歌词颜色'), findsOneWidget);

      final beforeStart = scope.read(appearanceProvider).lyricUnplayedStart;
      final beforeEnd = scope.read(appearanceProvider).lyricUnplayedEnd;
      await tester.tap(find.text('左右渐变'));
      await tester.pumpAndSettle();
      expect(scope.read(appearanceProvider).lyricGradientVertical, isFalse);

      await tester.tap(find.text('互换'));
      await tester.pumpAndSettle();
      expect(scope.read(appearanceProvider).lyricUnplayedStart, beforeEnd);
      expect(scope.read(appearanceProvider).lyricUnplayedEnd, beforeStart);

      // Toggle light wallpaper preview & reset back to follow_theme
      await tester.tap(find.text('深色底'));
      await tester.pumpAndSettle();
      expect(find.text('浅色底'), findsOneWidget);

      await tester.tap(find.text('跟随主题'));
      await tester.pumpAndSettle();
      expect(
        scope.read(appearanceProvider).lyricColorPresetId,
        kLyricColorFollowTheme,
      );
    },
  );

  test('DesktopLyricsService builds played/unplayed gradient payload', () async {
    const colors = ResolvedLyricColors(
      playedStart: 0xFFEDE5FF,
      playedEnd: 0xFF9B72FF,
      unplayedStart: 0xFFF9FAFF,
      unplayedEnd: 0xFFD9DFF2,
      gradientVertical: true,
      isFollowTheme: false,
    );
    await DesktopLyricsService().applySettings(
      enabled: false,
      mode: DesktopLyricsMode.floating,
      locked: false,
      showTranslation: true,
      fontSize: 24,
      taskbarFontPercent: 40,
      widthPercent: 0,
      crossSize: 0,
      font: 'Microsoft YaHei UI',
      outline: 0xC80C0E14,
      accentColor: const Color(0xFF1ED760),
      lyricColors: colors,
    );
    final payload = DesktopLyricsService().buildUpdatePayload(
      mainText: '春が灯り',
      transText: 'When Spring Glows',
      isPlaying: true,
      lineProgress: 0.55,
    );
    expect(payload['playedStart'], 0xFFEDE5FF);
    expect(payload['playedEnd'], 0xFF9B72FF);
    expect(payload['unplayedStart'], 0xFFF9FAFF);
    expect(payload['unplayedEnd'], 0xFFD9DFF2);
    expect(payload['gradientVertical'], isTrue);
    expect(payload['customLyricColors'], isTrue);
    expect(payload['outline'], 0xC80C0E14);

    // Restoring follow_theme marks customLyricColors false and tracks seed.
    await DesktopLyricsService().applySettings(
      enabled: false,
      mode: DesktopLyricsMode.floating,
      locked: false,
      showTranslation: true,
      fontSize: 22,
      taskbarFontPercent: 40,
      widthPercent: 0,
      crossSize: 0,
      font: 'Microsoft YaHei UI',
      outline: 0xC80C0E14,
      accentColor: const Color(0xFF1ED760),
    );
    final followPayload = DesktopLyricsService().buildUpdatePayload(
      mainText: '春が灯り',
      transText: '',
      isPlaying: false,
      lineProgress: 0.0,
    );
    expect(followPayload['customLyricColors'], isFalse);
    expect(followPayload['unplayedStart'], kDefaultLyricUnplayedArgb);
    expect(followPayload['taskbarStackedTranslation'], isFalse);
  });

  test('calibrateLyricOutline keeps dark outlines exact and tempers high-luminance glare', () {
    final none = calibrateLyricOutline(0x00000000, 2.2);
    expect(none.hasOutline, isFalse);
    expect(none.strokeWidth, 0);

    // Dark presets keep exact ARGB and stroke width.
    final ink = calibrateLyricOutline(0xC80C0E14, 2.2);
    expect(ink.hasOutline, isTrue);
    expect(ink.color.toARGB32(), 0xC80C0E14);
    expect(ink.strokeWidth, 2.2);

    final purple = calibrateLyricOutline(0xFF4E275C, 2.2);
    expect(purple.color.toARGB32(), 0xFF4E275C);
    expect(purple.strokeWidth, 2.2);

    // High-luminance custom colors (#DDD700 / #FFFFFF) preserve exact RGB hue
    // while moderating stroke width, alpha, and dark drop-shadow glare.
    final yellow = calibrateLyricOutline(0xDCDDD700, 2.2);
    expect(yellow.hasOutline, isTrue);
    expect(yellow.color.toARGB32() & 0x00FFFFFF, 0xDDD700);
    expect((yellow.color.toARGB32() >> 24) & 0xFF, lessThan(0xDC));
    expect(yellow.strokeWidth, lessThan(2.2));
    expect(yellow.strokeWidth, greaterThan(1.5));
    expect(yellow.shadowOpacity, lessThan(ink.shadowOpacity));

    final white = calibrateLyricOutline(0xFFFFFFFF, 2.2);
    expect(white.color.toARGB32() & 0x00FFFFFF, 0xFFFFFF);
    expect((white.color.toARGB32() >> 24) & 0xFF, lessThanOrEqualTo(0xB8));
    expect(white.strokeWidth, lessThan(yellow.strokeWidth));
  });
}
