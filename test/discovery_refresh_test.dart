import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/pages/home/home_page.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/pages/home/provider.dart';

PlaylistBrief item(int i) => PlaylistBrief(id: i, name: '歌单$i', picUrl: '');

class _Api extends Fake implements NeteaseApiService {
  int calls = 0;
  int radar = 1;
  bool fail = false;
  bool repeat = false;
  Completer<void>? pending;

  @override
  Future<List<PlaylistBrief>> radarPlaylists() async => [item(radar)];
  @override
  Future<List<PlaylistBrief>> recommendPlaylists() async => [
    item(1),
    item(2),
    item(2),
  ];
  @override
  Future<List<MediaItem>> recommendSongs() async => [];
  @override
  Future<List<MediaItem>> personalizedNewSongs({int limit = 20}) async => [];
  @override
  Future<List<PlaylistBrief>> discoverPlaylists({
    required int offset,
    int limit = 30,
    String category = '全部',
  }) async {
    final page = calls++;
    await pending?.future;
    if (fail) throw Exception();
    if (repeat) return [item(1), item(2)];
    return [
      item(1),
      item(2),
      ...List.generate(limit, (i) => item(3 + page * limit + i)),
    ];
  }
}

void main() {
  late ProviderContainer container;
  late _Api api;
  HomeFeed feed() => container.read(newAlbumProvider.notifier);
  HomeData data() => container.read(newAlbumProvider).requireValue;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    api = _Api();
    container = ProviderContainer.test(
      overrides: [
        homeApiProvider.overrideWithValue(api),
        mediaItemProvider.overrideWith((_) => const Stream.empty()),
        popularArtistsProvider.overrideWith((_) async => []),
      ],
    );
    await container.read(newAlbumProvider.future);
  });

  test('推荐优先，连续换批和下拉刷新过滤雷达和已看歌单', () async {
    expect(data().playlists.single.id, 2);
    final seen = {1, 2};
    for (var i = 0; i < 8; i++) {
      expect(
        await feed().refresh(
          i.isEven ? HomeRefresh.playlists : HomeRefresh.all,
        ),
        isNull,
      );
      expect(data().playlists, hasLength(8));
      expect(data().playlists.every((p) => seen.add(p.id)), isTrue);
    }
    expect(api.calls, 3);
  });

  test('失败或接口只返回旧内容时保留原列表并允许重试', () async {
    api.fail = true;
    expect(await feed().refresh(HomeRefresh.playlists), isNotNull);
    expect(data().refreshing, isNull);
    api.fail = false;
    api.repeat = true;
    expect(await feed().refresh(HomeRefresh.playlists), isNotNull);
    expect(data().playlists.single.id, 2);
    api.repeat = false;
    expect(await feed().refresh(HomeRefresh.playlists), isNull);
  });

  test('重复点击不并发，账号重载后丢弃旧请求', () async {
    api.pending = Completer<void>();
    final request = feed().refresh(HomeRefresh.playlists);
    await feed().refresh(HomeRefresh.playlists);
    expect(api.calls, 1);
    container.invalidate(newAlbumProvider);
    await container.read(newAlbumProvider.future);
    api.pending!.complete();
    await request;
    expect(data().playlists.single.id, 2);
  });

  test('单独刷新雷达不更换推荐', () async {
    expect(await feed().refresh(HomeRefresh.radar), isNotNull);
    api.radar = 5;
    expect(await feed().refresh(HomeRefresh.radar), isNull);
    expect(data().radarPlaylists.single.id, 5);
    expect(data().playlists.single.id, 2);
    expect(api.calls, 0);
  });

  for (final width in [360.0, 1180.0]) {
    testWidgets('首页换批 $width', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 810);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: HomePage())),
        ),
      );
      await t.pumpAndSettle();
      final button = find.text('换一批');
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      expect(data().playlists, hasLength(8));
      expect(find.text('歌单2'), findsNothing);
      expect(find.text(data().playlists.first.name), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
