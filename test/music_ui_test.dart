import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/pages/home/provider.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';
import 'package:mikazsukis_playlist/pages/search/search_page.dart';
import 'package:mikazsukis_playlist/pages/user/provider.dart';
import 'package:mikazsukis_playlist/pages/user/user_page.dart';

const library = UserLibraryData(
  user: NeteaseUser(userId: 1, nickname: '测试', avatarUrl: ''),
  playlists: [
    PlaylistBrief(
      id: 1,
      name: '夜航',
      picUrl: '',
      creatorName: '林',
      trackCount: 9,
    ),
    PlaylistBrief(
      id: 2,
      name: '午后',
      picUrl: '',
      creatorName: '江',
      trackCount: 30,
    ),
  ],
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    double width = 360,
    UserLibraryData data = library,
    Completer<SearchResults>? pending,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 720);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userLibraryProvider.overrideWith((_) async => data),
          mediaItemProvider.overrideWith((_) => const Stream.empty()),
          popularArtistsProvider.overrideWith(
            (_) async => List.generate(
              24,
              (i) => ArtistBrief(id: i + 1, name: '音乐人$i', picUrl: ''),
            ),
          ),
          catalogSearchProvider.overrideWithValue((
            query,
            kind, {
            int offset = 0,
            int limit = 30,
          }) async {
            if (kind == SearchKind.song && pending != null) {
              return pending.future;
            }
            if (kind == SearchKind.artist) {
              return const SearchResults(
                artists: [ArtistBrief(id: 1, name: '搜索到的歌手', picUrl: '')],
              );
            }
            return SearchResults.fromJson(kind, {
              'songs': [
                {'id': offset + 1, 'name': '歌曲$offset'},
              ],
              'songCount': 2,
            });
          }),
        ],
        child: MaterialApp(home: Scaffold(body: page)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  testWidgets(
    'a late song request cannot replace the artist tab; history is removable',
    (tester) async {
      final pending = Completer<SearchResults>();
      await pump(tester, const SearchPage(initialQuery: '风'), pending: pending);
      await tester.tap(find.text('歌手'));
      await tester.pumpAndSettle();
      pending.complete(const SearchResults());
      await tester.pumpAndSettle();
      expect(find.text('搜索到的歌手'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.text('风'), findsOneWidget);
      await tester.tap(find.text('清空'));
      await tester.pumpAndSettle();
      expect(find.text('风'), findsNothing);
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(find.text('风'), findsOneWidget);
      // Hot artists are hidden by default; enable the setting to verify paging.
      expect(find.text('换一批'), findsNothing);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SearchPage)),
      );
      await container.read(appearanceProvider.notifier).setShowHotArtists(true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('换一批'));
      await tester.pumpAndSettle();
      expect(find.text('音乐人0'), findsNothing);
    },
  );
  testWidgets('pagination keeps already loaded tracks', (tester) async {
    await pump(tester, const SearchPage(initialQuery: '风'), width: 940);
    await tester.pumpAndSettle();
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(find.text('歌曲0'), findsOneWidget);
    expect(find.text('歌曲1'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
  });
  testWidgets('compact library can sort, change view and filter by creator', (
    tester,
  ) async {
    await pump(tester, const UserPage(), width: 320);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('切换为列表'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('歌单排序'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.text('歌曲最多')));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('午后')).dy,
      lessThan(tester.getTopLeft(find.text('夜航')).dy),
    );
    await tester.enterText(find.byType(TextField), '林');
    await tester.pumpAndSettle();
    expect(find.text('午后'), findsNothing);
    expect(find.text('夜航'), findsOneWidget);
  });
  testWidgets('local music stays accessible to guests', (tester) async {
    await pump(
      tester,
      const UserPage(),
      data: const UserLibraryData(user: null, playlists: []),
    );
    await tester.pumpAndSettle();
    expect(find.text('本地音乐'), findsOneWidget);
    expect(find.text('登录网易云音乐'), findsOneWidget);
  });
}
