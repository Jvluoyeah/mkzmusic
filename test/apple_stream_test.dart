import 'dart:io';
import 'package:mikazsukis_playlist/widgets/lyric/mode/lyric_line.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'package:mikazsukis_playlist/widgets/lyric/apple_words.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/apple_options.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/widgets/apple_now_playing_backdrop.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('逐行歌词按当前行区间渐亮，支持罗马音及尾句', () {
    const line = LyricLine(
      text: '春风',
      timestamp: Duration(seconds: 4),
      roman: 'chun feng',
    );
    final cue = line.highlightCue(const Duration(seconds: 7));
    expect(cue.words.single.startMs, 4000);
    expect(cue.words.single.durationMs, 3000);
    expect(
      line.highlightCue(null, romanized: true).words.single.text,
      'chun feng',
    );
    expect(
      line.highlightCue(Duration.zero).words.single.durationMs,
      greaterThan(0),
    );
    expect(identical(cue.highlightCue(null), cue), isTrue);
  });
  test('流量音质独立保存，Wi-Fi 优先，清除后跟随默认设置', () async {
    SharedPreferences.setMockInitialValues({'api_enhanced_use_external': true});
    final api = NeteaseApiService();
    await api.init();
    await api.setAudioLevel('lossless');
    await api.setCellularLevel('standard');
    await api.init();
    expect(api.playbackLevel(true), 'standard');
    expect(api.playbackLevel(false), 'lossless');
    expect(
      NeteaseApiService.cellularTransport([ConnectivityResult.mobile]),
      isTrue,
    );
    expect(
      NeteaseApiService.cellularTransport([
        ConnectivityResult.mobile,
        ConnectivityResult.wifi,
      ]),
      isFalse,
    );
    expect(
      NeteaseApiService.cellularTransport([ConnectivityResult.ethernet]),
      isFalse,
    );
    await api.setCellularLevel('');
    expect(api.playbackLevel(true), 'lossless');
  });

  test('逐字时间保留空格和标点，译文、罗马音按时间对齐', () {
    final lines = NeteaseApiService.parseLrc(
      '[00:01]A B!',
      yrc: '[1000,700](1000,200,0)A (1200,500,0)B!',
      ytrans: '[00:01.1]译文',
      yroman: '[00:01.2]a b',
    );
    expect(lines.single.text, 'A B!');
    expect(lines.single.words.last.startMs, 1200);
    expect(lines.single.words.last.durationMs, 500);
    expect(lines.single.roman, 'a b');
    expect(lines.single.timedRoman!.words.last.startMs, 1200);
    final partial = NeteaseApiService.parseLrc(
      '[00:01]A\n[00:04]B',
      yrc: '[1000,200](1000,200,0)A',
    );
    expect(partial.map((line) => line.text), ['A', 'B']);
    expect(lines.single.translation, '译文');
    final legacy = NeteaseApiService.parseLrc(
      '[00:01]保留',
      yrc: '[0,250]坏数据',
      roman: '[00:01]bao liu',
    );
    expect(legacy.single.roman, 'bao liu');
    expect(legacy.single.words, isEmpty);
  });

  test('偏移合并并在重开后保留，重置样式不清除单曲偏移', () async {
    SharedPreferences.setMockInitialValues({});
    await AppleOptionsController.init();
    final a = ProviderContainer.test();
    final c = a.read(appleOptionsProvider.notifier);
    c.set(AppleOption.offset, -3);
    c.set(AppleOption.background, 4);
    c.songOffset('1', 5);
    final b = ProviderContainer.test();
    expect(b.read(appleOptionsProvider).offsetFor('1').inMilliseconds, 200);
    expect(b.read(appleOptionsProvider).offsetFor('2').inMilliseconds, -300);
    expect(b.read(appleOptionsProvider)[AppleOption.background], 4);
    b.read(appleOptionsProvider.notifier).reset();
    expect(b.read(appleOptionsProvider).offsetFor('1').inMilliseconds, 500);
  });

  testWidgets('真实纹理绘制，暂停、静态流体与减少动画不持续调度帧', (t) async {
    final art = File('assets/images/banner.webp').absolute.uri.toString();
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    await t.runAsync(() async {
      await precacheImage(
        ResizeImage(
          buildCachedImageProvider(art, pWidth: 96, pHeight: 96),
          width: 8,
          height: 8,
          allowUpscaling: true,
        ),
        t.element(find.byType(SizedBox).first),
      );
    });
    Future<void> show(
      int mode, {
      bool playing = true,
      bool reduced = false,
    }) async {
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: AppleFluidBackdrop(
              artUrl: art,
              accentColor: Colors.blue,
              isPlaying: playing,
              options: AppleOptions({'background': mode}),
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 80));
    }

    await show(0);
    expect(t.binding.hasScheduledFrame, isTrue);
    await show(0, playing: false);
    await t.pumpAndSettle();
    expect(t.binding.hasScheduledFrame, isFalse);
    await show(1);
    await t.pumpAndSettle();
    await show(0, reduced: true);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
  testWidgets('跨行逐字高亮与拖动不改变文字布局', (t) async {
    final line = NeteaseApiService.parseLrc(
      '',
      yrc: '[0,2000](0,800,0)第一段 (800,1200,0)第二段歌词',
    ).single;
    final positions = StreamController<Duration>();
    addTearDown(positions.close);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 80,
              child: AppleWords(
                line: line,
                positions: positions.stream,
                initial: Duration.zero,
                offset: Duration.zero,
                glow: true,
              ),
            ),
          ),
        ),
      ),
    );
    final size = t.getSize(find.byType(AppleWords));
    for (final ms in [500, 1200, 1900, 200, 2100]) {
      positions.add(Duration(milliseconds: ms));
      await t.pump();
      await t.pumpAndSettle();
      expect(t.getSize(find.byType(AppleWords)), size);
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('律动只在启用且播放时取样', (t) async {
    const channel = MethodChannel('lunote/session_level');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      return .55;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> show(bool playing, bool enabled) async {
      await t.pumpWidget(
        MaterialApp(
          home: AppleFluidBackdrop(
            artUrl: '',
            accentColor: Colors.orange,
            isPlaying: playing,
            options: AppleOptions({'reactive': enabled ? 1 : 0}),
          ),
        ),
      );
      for (int i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 75));
      }
    }

    await show(true, false);
    expect(calls, 0);
    await show(true, true);
    expect(calls, greaterThan(0));
    final before = calls;
    await show(false, true);
    expect(calls, before);
    await t.pumpAndSettle();
  }, skip: !Platform.isWindows);
}
