import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/playback_health.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';
import 'package:mikazsukis_playlist/pages/playlist/playlist_page.dart';
import 'package:mikazsukis_playlist/pages/playlist/provider.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';

void main() {
  testWidgets('recovery waits for transport and cancels stale requests', (
    t,
  ) async {
    var online = false;
    var current = true;
    Future<bool> wait() => waitForAudioNetwork(
      connected: () async => online,
      stillCurrent: () => current,
    );
    final first = wait();
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    online = true;
    await t.pump(const Duration(seconds: 1));
    expect(await first, isTrue);
    online = false;
    final stale = wait();
    await t.pump();
    current = false;
    await t.pump(const Duration(seconds: 1));
    expect(await stale, isFalse);
    current = true;
    final bounded = wait();
    await t.pump();
    await t.pump(const Duration(seconds: 13));
    expect(await bounded, isTrue);
  });

  for (final width in [320.0, 360.0, 430.0]) {
    testWidgets('playlist header at $width', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 740);
      addTearDown(t.view.reset);
      const playlist = PlaylistBrief(
        id: 1,
        name: '华语私人雷达 | 最懂你的华语推荐 每日更新',
        picUrl: '',
        creatorName: '很长很长很长很长的歌单创建者',
        description: '歌单介绍',
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            mediaItemProvider.overrideWith((_) => const Stream.empty()),
            playlistDetailProvider(1).overrideWith(
              (_) async => const PlaylistData(playlist, [
                MediaItem(id: '1', title: '一首很长很长很长很长很长的歌曲'),
              ], Colors.blue),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 740),
                  textScaler: TextScaler.linear(width == 320 ? 1.4 : 1),
                ),
                child: const PlaylistPage(1),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final cover = t.getRect(find.byType(CachedImage).first);
      final button = t.getRect(find.text('播放全部 (1)'));
      expect(cover.bottom, lessThan(button.top));
      expect(button.center.dx, closeTo(width / 2, 25));
      expect(
        t.getTopLeft(find.text('歌单介绍')).dy,
        greaterThanOrEqualTo(cover.bottom),
      );
      expect(t.takeException(), isNull);
    });
  }
}
