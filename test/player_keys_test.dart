import 'package:mikazsukis_playlist/widgets/playback_seek_bar.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:mikazsukis_playlist/widgets/lyric/apple_words.dart';
import 'package:mikazsukis_playlist/common/apple_options.dart';
import 'package:go_router/go_router.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/player_keys.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/pages/setting/player_options.dart';
import 'package:mikazsukis_playlist/pages/play/desktop_play_page.dart';
import 'package:mikazsukis_playlist/pages/play/provider.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';
import 'package:mikazsukis_playlist/pages/main/main_page.dart';
import 'package:mikazsukis_playlist/router/app_router.dart';
import 'package:mikazsukis_playlist/widgets/lyric/mode/lyric_line.dart';

import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';

// Other layout tests persist the classic style in the shared preference cache.
class _ImmersiveStart extends AppearanceNotifier {
  @override
  AppearanceState build() =>
      const AppearanceState(appleNowPlaying: true, edgeCover: true);
}

class _Audio extends BaseAudioHandler implements MikazsukiMusicHandler {
  @override
  bool get diceEnabled => false;

  @override
  bool get canRollDice => false;

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
  }

  final seeks = <Duration>[];
  @override
  Stream<double> get volumeStream => const Stream.empty();
  @override
  Future<void> updateQueue(
    List<MediaItem> songs, {
    int index = 0,
    String queueName = '',
    bool save = true,
    bool autoPlay = true,
    bool fromRoom = false,
    Duration? position,
  }) async {}
  @override
  double get currentVolume => 50;
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration> get durationStream => const Stream.empty();
  @override
  Duration get currentPosition => Duration.zero;
  @override
  Duration get currentDuration => Duration.zero;
  @override
  Stream<SongPlayInfo?> get playInfoStream => const Stream.empty();
  @override
  SongPlayInfo? get currentPlayInfo => null;
  @override
  Stream<String> get errorStream => const Stream.empty();
  @override
  Future<void> flushPlaybackSession() async {}
  @override
  Future<void> flushScrobbleBeforeExit() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await playerKeys.init();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(PlayerKeys.channel, (call) async => []);
    addTearDown(
      () => messenger.setMockMethodCallHandler(PlayerKeys.channel, null),
    );
  });
  testWidgets('dragging previews progress without sending repeated seeks', (
    t,
  ) async {
    final audio = _Audio();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlaybackSeekBar(
            handler: audio,
            fallback: const Duration(minutes: 4),
            mobile: true,
            lines: const [
              LyricLine(text: '前半段', timestamp: Duration.zero),
              LyricLine(text: '预览行', timestamp: Duration(minutes: 2)),
            ],
          ),
        ),
      ),
    );
    final slider = find.byType(Slider);
    final gesture = await t.startGesture(t.getCenter(slider));
    await gesture.moveBy(const Offset(40, 0));
    await gesture.moveBy(const Offset(110, 0));
    await t.pump();
    expect(audio.seeks, isEmpty);
    expect(find.text('预览行'), findsOneWidget);
    await gesture.moveBy(const Offset(25, 0));
    await t.pump();
    final preview = t.widget<Slider>(slider).value;
    expect(preview, greaterThan(120000));
    await gesture.up();
    await t.pumpAndSettle();
    expect(audio.seeks, [Duration(milliseconds: preview.round())]);
    expect(find.text('预览行'), findsNothing);
  });

  test('key encoding, duplicate prevention and persistence', () async {
    expect(
      playerChord(
        LogicalKeyboardKey.arrowLeft,
        ctrl: true,
        alt: true,
        shift: false,
        meta: false,
      ),
      768 + 37,
    );
    expect(chordLabel(playerKeys.value(PlayerAction.screen, false)), 'F11');
    expect(playerKeys.conflict('local.play', 512 + 37), isNotNull);
    await playerKeys.bind('local.play', 32);
    playerKeys.toggleEffect(LyricEffect.rise);
    await playerKeys.init();
    expect(playerKeys.value(PlayerAction.play, false), 32);
    expect(playerKeys.effects, contains(LyricEffect.rise));
    await playerKeys.reset();
    expect(playerKeys.value(PlayerAction.play, false), 592);
  });
  test('Windows reports conflicts and releases keys while recording', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(PlayerKeys.channel, (call) async {
      final args = call.arguments as Map;
      return [if (args['global.play'] == 848) 'global.play'];
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(PlayerKeys.channel, null),
    );
    await playerKeys.enable(false, true);
    expect(playerKeys.occupied, contains('global.play'));
    playerKeys.recording = true;
    await playerKeys.refresh();
    expect(playerKeys.occupied, isEmpty);
    playerKeys.recording = false;
  }, skip: !Platform.isWindows);
  testWidgets(
    'active lyric gradually brightens then stays still without effects',
    (t) async {
      Widget line(bool active, Set<LyricEffect> effects) => MaterialApp(
        home: Scaffold(
          body: LyricMotion(
            active: active,
            large: true,
            base: 28,
            text: '慢慢浮现',
            effects: effects,
            onTap: () {},
          ),
        ),
      );
      int alpha() =>
          DefaultTextStyle.of(
            t.element(find.text('慢慢浮现')),
          ).style.color!.toARGB32() >>
          24;
      await t.pumpWidget(line(false, {LyricEffect.fade}));
      final start = alpha();
      await t.pumpWidget(line(true, {LyricEffect.fade}));
      await t.pump(const Duration(milliseconds: 400));
      final mid = alpha();
      await t.pumpAndSettle();
      expect(mid, greaterThan(start));
      expect(mid, lessThan(alpha()));
      await t.pumpWidget(line(false, {}));
      await t.pumpWidget(line(true, {}));
      expect(alpha(), 255);
    },
  );
  testWidgets('译文在原文高亮时保持固定亮度且无光晕', (t) async {
    Widget line(bool active) => MaterialApp(
      home: Scaffold(
        body: LyricMotion(
          active: active,
          large: true,
          appleStyle: true,
          options: const AppleOptions(),
          base: 28,
          text: '原文',
          translation: '译文',
          effects: const {LyricEffect.fade},
          onTap: () {},
        ),
      ),
    );
    void checkTranslation() {
      final rich = t.widget<RichText>(
        find.descendant(of: find.text('译文'), matching: find.byType(RichText)),
      );
      expect(rich.text.style!.color, Colors.white60);
      expect(rich.text.style!.shadows, isEmpty);
    }

    await t.pumpWidget(line(false));
    checkTranslation();
    await t.pumpWidget(line(true));
    await t.pump(const Duration(milliseconds: 280));
    checkTranslation();
    await t.pumpAndSettle();
    checkTranslation();
    expect(
      DefaultTextStyle.of(t.element(find.text('原文'))).style.color,
      Colors.white,
    );
  });

  testWidgets('record new binding and stack lyric effects', (t) async {
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: PlayerOptions())),
    );
    await t.tap(find.text('快捷键'));
    await t.pumpAndSettle();
    await t.tap(find.text('Ctrl + P'));
    await t.pumpAndSettle();
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.text('Ctrl + J'), findsOneWidget);
    await t.tap(find.byTooltip('关闭'));
    await t.pumpAndSettle();
    await t.tap(find.text('歌词动效与光效'));
    await t.pumpAndSettle();
    await t.tap(find.text('轻轻上浮'));
    await t.pumpAndSettle();
    expect(playerKeys.effects.length, 3);
    await t.ensureVisible(find.text('专辑封面光晕'));
    await t.tap(find.text('专辑封面光晕'));
    await t.pumpAndSettle();
    await playerKeys.init();
    expect(playerKeys.lights, {PlayerGlow.lyric, PlayerGlow.progress});
  });
  for (final size in [
    const Size(840, 600),
    const Size(1180, 810),
    const Size(860, 600),
    const Size(1440, 900),
    const Size(390, 800),
    const Size(320, 568),
    const Size(390, 844),
    const Size(740, 360),
    const Size(568, 320),
    const Size(820, 610),
  ]) {
    testWidgets('player layout $size', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final shell = size.width == 1180;
      final router = shell
          ? GoRouter(
              routes: [
                ShellRoute(
                  builder: (_, _, child) =>
                      DesktopExpressiveShell(child: child),
                  routes: [
                    GoRoute(path: '/', builder: (_, _) => const Text('发现首页')),
                    GoRoute(
                      path: AppRouter.play,
                      builder: (_, _) => const DesktopPlayPage(),
                    ),
                  ],
                ),
              ],
            )
          : null;
      if (router != null) addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            if (shell) appearanceProvider.overrideWith(_ImmersiveStart.new),
            playerAudioProvider.overrideWithValue(_Audio()),
            mediaItemProvider.overrideWith(
              (_) => Stream.value(
                MediaItem(
                  artUri:
                      shell ||
                          size.width == 840 ||
                          (size.width < 820 && size.height != 800)
                      ? File('assets/images/logo.webp').absolute.uri
                      : null,
                  id: '123',
                  title: '夜航',
                  artist: '无名',
                  album: '长夜',
                  duration: const Duration(minutes: 4),
                ),
              ),
            ),
            playbackStateProvider.overrideWith((_) => const Stream.empty()),
            getMediaLyricProvider.overrideWith(
              (_) async => List.generate(
                1200,
                (i) => LyricLine(
                  text: '第 $i 行测试歌词',
                  translation: 'A second line',
                  timestamp: Duration(seconds: 4 * i),
                ),
              ),
            ),
          ],
          child: router == null
              ? MaterialApp(home: DesktopPlayPage(immersive: size.width > 840))
              : MaterialApp.router(routerConfig: router),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      if (size.width < 820 && size.height != 800) {
        expect(find.byTooltip('切换为经典封面'), findsNothing);
        expect(find.byTooltip('切换为铺满封面'), findsNothing);
        if (size.height > size.width) {
          final controls = find.byTooltip('播放列表');
          expect(
            t.getBottomLeft(controls).dy,
            lessThanOrEqualTo(size.height - 20),
          );
          await t.fling(find.byType(PageView), const Offset(-400, 0), 900);
          await t.pumpAndSettle();
          expect(
            t.getBottomLeft(controls).dy,
            lessThanOrEqualTo(size.height - 20),
          );
        }
        expect(find.text('第 0 行测试歌词'), findsOneWidget);
        if (size.height > size.width) {
          final pager = t.state(find.byType(PageView));
          expect(
            t.getSize(find.bySemanticsLabel('歌词').first).width,
            greaterThanOrEqualTo(40),
          );
          if (find.byTooltip('关闭 Apple Music 沉浸效果').evaluate().isNotEmpty) {
            await t.tap(find.byTooltip('关闭 Apple Music 沉浸效果'));
            await t.pumpAndSettle();
          }
          for (final action in ['开启', '关闭']) {
            await t.tap(find.byTooltip('$action Apple Music 沉浸效果'));
            await t.pumpAndSettle();
            expect(t.state(find.byType(PageView)), same(pager));
            expect(find.text('第 0 行测试歌词').hitTestable(), findsOneWidget);
          }
          await t.tap(find.byTooltip('开启 Apple Music 沉浸效果'));
          await t.pumpAndSettle();
          expect(find.byTooltip('关闭 Apple Music 沉浸效果'), findsOneWidget);
          expect(find.text('第 0 行测试歌词').hitTestable(), findsOneWidget);
          final listFinder = find.byType(ScrollablePositionedList);
          final maskFinder = find.ancestor(
            of: listFinder,
            matching: find.byType(ShaderMask),
          );
          expect(maskFinder, findsOneWidget);
          expect(
            t.getRect(maskFinder),
            equals(t.getRect(listFinder)),
          );
          expect(
            t.getTopLeft(find.byTooltip('返回')).dx,
            greaterThanOrEqualTo(10),
          );
          await t.tap(find.text('封面'));
          await t.pump();
          await t.pump(const Duration(milliseconds: 45));
          await t.tap(find.text('歌词'));
          await t.pumpAndSettle();
          expect(t.widget<PageView>(find.byType(PageView)).controller!.page, 1);
        }
        expect(t.takeException(), isNull);
      }
      if (size.width == 840) {
        expect(find.byType(LyricMotion).evaluate().length, lessThan(50));
        final row = find.text('第 0 行测试歌词');
        expect(t.getTopLeft(row).dx, greaterThan(size.width / 2));
        for (var i = 0; i < 3; i++) {
          await t.tap(find.byTooltip('关闭 Apple Music 沉浸效果'));
          await t.pump();
          await t.tap(find.byTooltip('开启 Apple Music 沉浸效果'));
          await t.pump();
          expect(t.takeException(), isNull);
          expect(find.byType(LyricMotion).evaluate().length, lessThan(50));
        }
        // Apple Music immersive mode is enabled by default; toggle it off to
        // verify fallback directly to the unified full-bleed edge-cover layout
        // (no duplicate classic controls).
        expect(find.byTooltip('关闭 Apple Music 沉浸效果'), findsOneWidget);
        await t.tap(find.byTooltip('关闭 Apple Music 沉浸效果'));
        await t.pumpAndSettle();
        expect(find.byTooltip('切换为经典封面'), findsNothing);
        expect(find.byTooltip('上一首'), findsNothing);
        expect(row, findsOneWidget);
      }
      if (shell) {
        await t.tap(find.text('夜航'));
        await t.pumpAndSettle();
        expect(find.byType(Md3eDesktopGlassRail), findsNothing);
        expect(find.byType(PlaybackSeekBar), findsOneWidget);
        await t.tap(find.byTooltip('仅封面'));
        await t.pumpAndSettle();
        expect(find.byType(LyricMotion), findsNothing);
        await t.tap(find.byTooltip('仅歌词'));
        await t.pumpAndSettle();
        expect(find.byType(PlaybackSeekBar), findsNothing);
        expect(find.byType(LyricMotion), findsWidgets);
        await t.tap(find.byTooltip('仅歌词'));
        await t.pumpAndSettle();
        expect(find.byType(AppleWords), findsOneWidget);
        await t.tap(find.byTooltip('逐字高亮'));
        await t.pumpAndSettle();
        expect(find.byType(AppleWords), findsNothing);
        await t.tap(find.byTooltip('沉浸设置'));
        await t.pumpAndSettle();
        expect(find.text('流体画质'), findsOneWidget);
        final menu = t.element(find.text('流体画质'));
        expect(DefaultTextStyle.of(menu).style.fontFamily, 'NotoSansSC');
        await t.ensureVisible(find.text('逐字高亮'));
        await t.pumpAndSettle();
        await t.tap(find.text('逐字高亮'));
        await t.pumpAndSettle();
        expect(find.byType(AppleWords), findsOneWidget);
        final container = ProviderScope.containerOf(
          t.element(find.byType(AppleWords)),
          listen: false,
        );
        final settings = container.read(appleOptionsProvider.notifier);
        settings.set(AppleOption.originalSize, 6);
        settings.set(AppleOption.font, 4);
        await t.pumpAndSettle();
        final liveStyle = DefaultTextStyle.of(
          t.element(find.byType(AppleWords)),
        ).style;
        expect(liveStyle.fontFamily, 'Microsoft YaHei');
        expect(liveStyle.fontSize, greaterThan(32));
        settings.reset();
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('关闭'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('关闭 Apple Music 沉浸效果'));
        await t.pumpAndSettle();
        expect(find.byType(Md3eDesktopGlassRail), findsOneWidget);
        expect(find.byType(PlaybackSeekBar), findsOneWidget);
        expect(find.byTooltip('切换为经典封面'), findsNothing);
        await t.tap(find.byTooltip('开启 Apple Music 沉浸效果'));
        await t.pumpAndSettle();
        expect(find.byType(PlaybackSeekBar), findsOneWidget);
        expect(find.byType(Md3eDesktopGlassRail), findsNothing);
        await t.tap(find.byTooltip('返回'));
        await t.pumpAndSettle();
        expect(find.text('发现首页'), findsOneWidget);
        expect(find.byType(Md3eDesktopGlassRail), findsOneWidget);
      } else if (size.width > 840) {
        expect(find.text('第 0 行测试歌词'), findsOneWidget);
        expect(find.byTooltip('退出全屏 (Esc)'), findsOneWidget);
        await t.tap(find.byTooltip('歌词动效'));
        await t.pumpAndSettle();
        expect(find.text('缓慢浮现'), findsOneWidget);
        for (final effect in LyricEffect.values) {
          await t.tap(find.text(effect.label));
          await t.pump();
          expect(t.takeException(), isNull);
        }
        await t.tap(find.text('完成'));
        await t.pumpAndSettle();
        expect(find.byType(LyricMotion).evaluate().length, lessThan(50));
        expect(find.text('第 0 行测试歌词'), findsOneWidget);
      }
    });
  }

  testWidgets(
    'Escape exits desktop fullscreen even when focus escapes above MainPage, while dismissing dialogs first',
    (t) async {
      if (!desktopPlayer) return;
      SharedPreferences.setMockInitialValues({});
      await playerKeys.init();

      final fullScreenCalls = <bool>[];
      const wmChannel = MethodChannel('window_manager');
      const trayCh = MethodChannel('mikazsuki/tray');
      const keysCh = MethodChannel('mikazsuki/player_keys');
      const lyricsCh = MethodChannel('mikazsuki/desktop_lyrics');
      const connCh = MethodChannel('dev.fluttercommunity.plus/connectivity');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(wmChannel, (call) async {
        if (call.method == 'setFullScreen') {
          final args = call.arguments as Map?;
          fullScreenCalls.add(args?['isFullScreen'] == true);
        }
        return true;
      });
      messenger.setMockMethodCallHandler(trayCh, (_) async => false);
      messenger.setMockMethodCallHandler(keysCh, (_) async => <String>[]);
      messenger.setMockMethodCallHandler(lyricsCh, (_) async => null);
      messenger.setMockMethodCallHandler(connCh, (_) async => <String>['wifi']);
      addTearDown(() {
        messenger.setMockMethodCallHandler(wmChannel, null);
        messenger.setMockMethodCallHandler(trayCh, null);
        messenger.setMockMethodCallHandler(keysCh, null);
        messenger.setMockMethodCallHandler(lyricsCh, null);
        messenger.setMockMethodCallHandler(connCh, null);
      });

      final shellButtonFocus = FocusNode(debugLabel: 'ShellButton');
      addTearDown(shellButtonFocus.dispose);

      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);

      final router = GoRouter(
        initialLocation: AppRouter.home,
        routes: [
          ShellRoute(
            builder: (_, _, child) => MainPage(child: child),
            routes: [
              GoRoute(
                path: AppRouter.home,
                builder: (_, _) => Center(
                  child: ElevatedButton(
                    focusNode: shellButtonFocus,
                    onPressed: () =>
                        playerKeys.onAction?.call(PlayerAction.screen),
                    child: const Text('进入全屏按钮'),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await t.pumpWidget(
        ProviderScope(
          overrides: [
            appearanceProvider.overrideWith(_ImmersiveStart.new),
            playerAudioProvider.overrideWithValue(_Audio()),
            mediaItemProvider.overrideWith(
              (_) => Stream.value(
                const MediaItem(
                  id: '123',
                  title: '夜航',
                  artist: '无名',
                  album: '长夜',
                  duration: Duration(minutes: 4),
                ),
              ),
            ),
            playbackStateProvider.overrideWith((_) => const Stream.empty()),
            getMediaLyricProvider.overrideWith((_) async => const []),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await t.pumpAndSettle();

      // 1. Focus inside DesktopExpressiveShell, then enter fullscreen.
      shellButtonFocus.requestFocus();
      await t.pump();
      await t.tap(find.text('进入全屏按钮'));
      await t.pumpAndSettle();
      expect(fullScreenCalls, [true]);
      expect(find.byTooltip('退出全屏 (Esc)'), findsOneWidget);

      // Pressing Esc immediately exits fullscreen.
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(fullScreenCalls, [true, false]);
      expect(find.byTooltip('退出全屏 (Esc)'), findsNothing);

      // 2. Re-enter fullscreen and simulate focus escaping to rootScope.
      playerKeys.onAction?.call(PlayerAction.screen);
      await t.pumpAndSettle();
      expect(find.byTooltip('退出全屏 (Esc)'), findsOneWidget);
      FocusManager.instance.rootScope.requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(fullScreenCalls, [true, false, true, false]);
      expect(find.byTooltip('退出全屏 (Esc)'), findsNothing);

      // 3. Hovering "退出全屏 (Esc)" opens a Tooltip whose Flutter early key
      //    handler would otherwise swallow Escape; Esc must still exit fullscreen.
      playerKeys.onAction?.call(PlayerAction.screen);
      await t.pumpAndSettle();
      expect(find.byTooltip('退出全屏 (Esc)'), findsOneWidget);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(t.getCenter(find.byTooltip('退出全屏 (Esc)')));
      await t.pump(const Duration(seconds: 2));
      expect(find.text('退出全屏 (Esc)'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byTooltip('退出全屏 (Esc)'), findsNothing);
      expect(fullScreenCalls, [true, false, true, false, true, false]);

      // 4. Open a dialog inside fullscreen: 1st Esc closes dialog, 2nd exits fullscreen.
      playerKeys.onAction?.call(PlayerAction.screen);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('歌词动效'));
      await t.pumpAndSettle();
      expect(find.text('缓慢浮现'), findsOneWidget);

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('缓慢浮现'), findsNothing);
      expect(find.byTooltip('退出全屏 (Esc)'), findsOneWidget);

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byTooltip('退出全屏 (Esc)'), findsNothing);
      expect(fullScreenCalls, [true, false, true, false, true, false, true, false]);

      // Drain startup delayed update check timer (4s) cleanly.
      await t.pump(const Duration(seconds: 5));
    },
  );

  test(
    'in-app and global shortcut scopes persist toggles, report scoped conflicts, and reset independently',
    () async {
      expect(playerKeys.localEnabled, isTrue);
      expect(playerKeys.global, isFalse);

      // Independent in-app toggle persists across init.
      await playerKeys.setLocalEnabled(false);
      await playerKeys.init();
      expect(playerKeys.localEnabled, isFalse);

      // Conflict labels explicitly distinguish in-app vs global scope.
      expect(
        playerKeys.conflict('local.next', playerKeys.value(PlayerAction.play, false)),
        contains('程序内'),
      );
      if (playerKeys.supportsGlobalHotkeys) {
        expect(
          playerKeys.conflict(
            'local.next',
            playerKeys.value(PlayerAction.play, true),
          ),
          contains('全局'),
        );

        // Bind both scopes to custom chords, then reset only in-app scope.
        await playerKeys.bind('local.play', 512 + 74); // Ctrl + J
        await playerKeys.bind('global.play', 768 + 75); // Ctrl + Alt + K
        await playerKeys.reset(scope: ShortcutScope.inApp);
        expect(
          playerKeys.value(PlayerAction.play, false),
          playerKeys.defaultKey(PlayerAction.play, false),
        );
        expect(playerKeys.value(PlayerAction.play, true), 768 + 75);

        // Reset only global scope.
        await playerKeys.reset(scope: ShortcutScope.global);
        expect(
          playerKeys.value(PlayerAction.play, true),
          playerKeys.defaultKey(PlayerAction.play, true),
        );
      }
    },
  );

  testWidgets(
    'shortcuts dialog clearly separates in-app and global tabs with independent switches',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: PlayerOptions())),
      );
      expect(find.textContaining('程序内已开启'), findsOneWidget);

      await t.tap(find.text('快捷键'));
      await t.pumpAndSettle();

      // Default tab is in-app shortcuts.
      expect(find.text('程序内快捷键'), findsOneWidget);
      expect(find.text('全局快捷键'), findsOneWidget);
      expect(find.text('启用程序内快捷键'), findsOneWidget);
      expect(find.text('Ctrl + P'), findsOneWidget);

      // Toggle in-app shortcuts off.
      await t.tap(find.text('启用程序内快捷键'));
      await t.pumpAndSettle();
      expect(playerKeys.localEnabled, isFalse);

      // Switch to global shortcuts tab.
      await t.tap(find.text('全局快捷键'));
      await t.pumpAndSettle();
      if (playerKeys.supportsGlobalHotkeys) {
        expect(find.text('启用全局快捷键'), findsOneWidget);
        expect(find.text('Ctrl + Alt + P'), findsOneWidget);
        await t.tap(find.text('启用全局快捷键'));
        await t.pumpAndSettle();
        expect(playerKeys.global, isTrue);
      }
      expect(t.takeException(), isNull);
    },
  );
}
