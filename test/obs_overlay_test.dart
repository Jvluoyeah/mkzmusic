import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/obs_overlay_service.dart';
import 'package:mikazsukis_playlist/pages/setting/obs_overlay_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ObsOverlayService().stop();
  });

  tearDown(() async {
    await ObsOverlayService().stop();
  });

  test('ObsOverlayService serves HTML and live bilingual state over loopback HTTP', () async {
    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = prevOverrides);

    final service = ObsOverlayService();
    final started = await service.startForTest(portOverride: 0);
    expect(started, isTrue);
    expect(service.isRunning, isTrue);
    expect(service.activePort, greaterThan(0));

    service.updateTrackForTest(
      const ObsTrackSnapshot(
        songId: '42',
        title: '春が灯り',
        artist: '米津玄師',
        artUrl: 'https://p1.music.126.net/example.jpg',
        coverRev: 1,
        playing: true,
        positionMs: 42000,
        durationMs: 204000,
        lyric: '探したよあなただけを',
        translation: '我一直在寻找你',
        nextLyric: 'こんなところにいたの',
      ),
    );

    final client = HttpClient();
    addTearDown(client.close);

    final htmlReq = await client.getUrl(Uri.parse(service.overlayUrl));
    final htmlRes = await htmlReq.close();
    expect(htmlRes.statusCode, HttpStatus.ok);
    final htmlBody = await utf8.decodeStream(htmlRes);
    expect(htmlBody, contains('style-vinyl'));
    expect(htmlBody, contains('EventSource'));

    final stateReq = await client.getUrl(
      Uri.parse('http://127.0.0.1:${service.activePort}/state'),
    );
    final stateRes = await stateReq.close();
    expect(stateRes.statusCode, HttpStatus.ok);
    final stateJson =
        jsonDecode(await utf8.decodeStream(stateRes)) as Map<String, dynamic>;
    final track = stateJson['track'] as Map<String, dynamic>;
    final settings = stateJson['settings'] as Map<String, dynamic>;
    expect(track['title'], '春が灯り');
    expect(track['lyric'], '探したよあなただけを');
    expect(track['translation'], '我一直在寻找你');
    expect(track['playing'], isTrue);
    expect(settings['style'], 'vinyl');
    expect(settings['showTranslation'], isTrue);
  });

  testWidgets('ObsOverlayPage renders preview and switches styles cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: ObsOverlayPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('OBS 直播歌词组件'), findsOneWidget);
    expect(find.text('旋转黑胶唱片'), findsOneWidget);
    expect(find.text('毛玻璃卡片'), findsOneWidget);
    expect(find.text('赛博霓虹'), findsOneWidget);

    await tester.ensureVisible(find.text('赛博霓虹'));
    await tester.tap(find.text('赛博霓虹'));
    await tester.pumpAndSettle();

    expect(ObsOverlayService().settings.style, ObsOverlayStyle.neon);
    expect(tester.takeException(), isNull);
  });

  test('ObsOverlayService concurrent enable then disable never leaks a live server', () async {
    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = prevOverrides);

    final service = ObsOverlayService();
    final f1 = service.updateSettings(
      service.settings.copyWith(enabled: true, port: 24567),
    );
    final f2 = service.updateSettings(
      service.settings.copyWith(enabled: false, port: 24567),
    );
    await Future.wait([f1, f2]);
    expect(service.isRunning, isFalse);
    expect(service.settings.enabled, isFalse);
  });
}
