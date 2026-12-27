import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/desktop_lyrics_service.dart';
import 'package:mikazsukis_playlist/common/platform_channels.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/widgets/player_sheets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppearanceNotifier.ensureInitialized();
  });
  setUp(() async {
    await (await SharedPreferences.getInstance()).clear();
  });
  test('vertical lines preserve emoji, combining marks and kana', () {
    expect(
      DesktopLyricsService.column('歌🌙e\u0301か\u3099'),
      '歌\n🌙\ne\u0301\nか\u3099',
    );
    expect(DesktopLyricsService.column(' 👩‍🎤夜 '), '👩‍🎤\n夜');
    expect(DesktopLyricsService.column(''), isEmpty);
  });

  test('segmentVerticalLyricRuns rotates English/digits/punct sideways and keeps CJK upright', () {
    // Pure English lyric merges into one continuous 90-degree sideways run.
    final en = segmentVerticalLyricRuns(
      DesktopLyricsService.column('ring, progress, unplugged, searching'),
    );
    expect(en, [
      const VerticalLyricRun(
        'ring, progress, unplugged, searching',
        VerticalLyricRunKind.sideways,
      ),
    ]);

    // Mixed Japanese + English separates upright kana/kanji from sideways run.
    final mixed = segmentVerticalLyricRuns(
      DesktopLyricsService.column('春が灯り - When Spring Glows'),
    );
    expect(mixed, [
      const VerticalLyricRun('春', VerticalLyricRunKind.upright),
      const VerticalLyricRun('が', VerticalLyricRunKind.upright),
      const VerticalLyricRun('灯', VerticalLyricRunKind.upright),
      const VerticalLyricRun('り', VerticalLyricRunKind.upright),
      const VerticalLyricRun(' ', VerticalLyricRunKind.space),
      const VerticalLyricRun(
        '- When Spring Glows',
        VerticalLyricRunKind.sideways,
      ),
    ]);

    // Vertical CJK punctuation (brackets, prolonged sound mark) rotates cleanly.
    final punct = segmentVerticalLyricRuns(
      DesktopLyricsService.column('「月ー」1999年'),
    );
    expect(punct, [
      const VerticalLyricRun('「', VerticalLyricRunKind.rotatedPunct),
      const VerticalLyricRun('月', VerticalLyricRunKind.upright),
      const VerticalLyricRun('ー', VerticalLyricRunKind.rotatedPunct),
      const VerticalLyricRun('」', VerticalLyricRunKind.rotatedPunct),
      const VerticalLyricRun('1999', VerticalLyricRunKind.sideways),
      const VerticalLyricRun('年', VerticalLyricRunKind.upright),
    ]);

    // Multiple spaces between CJK phrases collapse to a single vertical gap.
    final spaced = segmentVerticalLyricRuns(
      DesktopLyricsService.column('泪水  前进  解脱'),
    );
    expect(spaced, [
      const VerticalLyricRun('泪', VerticalLyricRunKind.upright),
      const VerticalLyricRun('水', VerticalLyricRunKind.upright),
      const VerticalLyricRun(' ', VerticalLyricRunKind.space),
      const VerticalLyricRun('前', VerticalLyricRunKind.upright),
      const VerticalLyricRun('进', VerticalLyricRunKind.upright),
      const VerticalLyricRun(' ', VerticalLyricRunKind.space),
      const VerticalLyricRun('解', VerticalLyricRunKind.upright),
      const VerticalLyricRun('脱', VerticalLyricRunKind.upright),
    ]);
  });

  testWidgets('vertical length and searched font survive mode changes', (
    t,
  ) async {
    const channel = DesktopLyricsChannel.channel;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (Platform.isLinux) {
        expect(call.method, DesktopLyricsChannel.pickFont);
        return 'Test Serif';
      }
      expect(call.method, DesktopLyricsChannel.listFonts);
      return ['Microsoft YaHei UI', 'Test Serif', 'Test Serif', 'KaiTi'];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    final settings = scope.read(appearanceProvider.notifier);
    await settings.setDesktopLyricsMode(DesktopLyricsMode.vertical);
    await settings.setLyricWidth(72);
    await settings.setCrossSize(172);
    await settings.setDesktopLyricsFontSize(52);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: const MaterialApp(
          home: Scaffold(
            body: Column(children: [LyricStylePicker(), LyricSizePicker()]),
          ),
        ),
      ),
    );
    expect(find.text('竖排高度 · 72%'), findsOneWidget);
    await t.tap(find.textContaining('字体 ·'));
    await t.pumpAndSettle();
    if (!Platform.isLinux) {
      await t.enterText(find.byType(TextField), 'SERIF');
      await t.pumpAndSettle();
      expect(find.text('Test Serif'), findsOneWidget);
      await t.tap(find.text('Test Serif'));
      await t.pumpAndSettle();
    }
    expect(find.text('字体 · Test Serif'), findsOneWidget);
    final restored = ProviderContainer();
    addTearDown(restored.dispose);
    final style = restored.read(appearanceProvider);
    expect(style.lyricFont, 'Test Serif');
    expect(style.desktopLyricsMode, DesktopLyricsMode.vertical);
    expect(style.lyricWidth, 72);
    expect(style.crossSize, 172);
    expect(style.activeFontSize, 52);
    expect(find.text('竖排宽度 · 172 px'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(3));
    await settings.setDesktopLyricsMode(DesktopLyricsMode.floating);
    await settings.setLyricWidth(56);
    await settings.setCrossSize(200);
    await settings.setDesktopLyricsFontSize(28);
    await t.pumpAndSettle();
    expect(find.text('横排高度 · 200 px'), findsOneWidget);
    expect(scope.read(appearanceProvider).activeFontSize, 28);
    await settings.setDesktopLyricsMode(DesktopLyricsMode.vertical);
    await t.pumpAndSettle();
    expect(scope.read(appearanceProvider).lyricWidth, 72);
    final saved = AppearanceNotifier.loadInitialState();
    expect(saved.activeFontSize, 52);
    expect(saved.desktopLyricsFontSize, 28);
    expect(saved.floatingHeight, 200);
    expect(saved.verticalWidth, 172);
    await t.tap(find.byTooltip('恢复自动宽度'));
    await t.pumpAndSettle();
    expect(scope.read(appearanceProvider).crossSize, 0);
    await t.tap(find.byTooltip('恢复自动高度'));
    await t.pumpAndSettle();
    expect(scope.read(appearanceProvider).lyricWidth, 0);
    expect(scope.read(appearanceProvider).floatingWidth, 56);
  });

  testWidgets('taskbar sizing is independent, bounded and persistent', (
    t,
  ) async {
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    final settings = scope.read(appearanceProvider.notifier);
    await settings.setDesktopLyricsFontSize(34);
    await settings.setLyricWidth(64);
    await settings.setDesktopLyricsMode(DesktopLyricsMode.taskbar);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: const MaterialApp(home: Scaffold(body: LyricSizePicker())),
      ),
    );
    if (Platform.isWindows) {
      expect(find.text('任务栏高度的 40%'), findsOneWidget);
      expect(find.text('任务栏翻译排布'), findsOneWidget);
      expect(find.text('同一层并排'), findsOneWidget);
      expect(find.text('两层叠排'), findsOneWidget);
      expect(scope.read(appearanceProvider).taskbarStackedTranslation, isFalse);
      await t.tap(find.text('两层叠排'));
      await t.pumpAndSettle();
      expect(scope.read(appearanceProvider).taskbarStackedTranslation, isTrue);
      expect(AppearanceNotifier.loadInitialState().taskbarStackedTranslation, isTrue);
      await t.tap(find.text('同一层并排'));
      await t.pumpAndSettle();
      expect(scope.read(appearanceProvider).taskbarStackedTranslation, isFalse);
    }
    await settings.setTaskbarFontPercent(85);
    await t.pumpAndSettle();
    expect(scope.read(appearanceProvider).taskbarFontPercent, 60);
    if (Platform.isWindows) {
      expect(find.text('任务栏高度的 60%'), findsOneWidget);
    }
    await settings.setTaskbarFontPercent(25);
    expect(scope.read(appearanceProvider).taskbarFontPercent, 30);
    await settings.setTaskbarFontPercent(46);
    expect(scope.read(appearanceProvider).lyricWidth, 0);
    await settings.setLyricWidth(28);
    final restored = ProviderContainer();
    addTearDown(restored.dispose);
    expect(restored.read(appearanceProvider).taskbarFontPercent, 46);
    expect(restored.read(appearanceProvider).taskbarWidth, 28);
    expect(restored.read(appearanceProvider).floatingWidth, 64);
    await t.tap(find.byTooltip('恢复自动宽度'));
    await t.pumpAndSettle();
    expect(scope.read(appearanceProvider).taskbarWidth, 0);
    if (Platform.isWindows) {
      await t.tap(find.byTooltip('恢复推荐字号（40%）'));
      await t.pumpAndSettle();
      expect(find.text('任务栏高度的 40%'), findsOneWidget);
    }
    await settings.setDesktopLyricsMode(DesktopLyricsMode.floating);
    await t.pumpAndSettle();
    expect(scope.read(appearanceProvider).lyricWidth, 64);
    expect(find.text('悬浮字号 34 px'), findsOneWidget);
  });
}
