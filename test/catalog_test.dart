import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';

void main() {
  test('profile, song pages, albums, MV and verification errors', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    const artist = {'id': 10, 'name': '歌手', 'briefDesc': '简介'};
    const album = {'id': 20, 'name': '唱片', 'artist': artist, 'size': 1};
    const song = {
      'id': 30,
      'name': '作品',
      'ar': [artist],
      'al': album,
      'mv': 40,
    };
    server.listen((request) async {
      final params = request.uri.queryParameters;
      final body = switch (request.uri.path) {
        '/cloudsearch' => {
          'result': switch (params['type']) {
            '1' => {
              'songCount': 2,
              'songs': [song],
            },
            '100' => {
              'artistCount': 1,
              'artists': [artist],
            },
            '10' => {
              'albumCount': 1,
              'albums': [album],
            },
            '1000' => {
              'playlistCount': 1,
              'playlists': [
                {'id': 50, 'name': '歌单', 'trackCount': 4},
              ],
            },
            _ => {},
          },
        },
        '/artists' => {'artist': artist},
        '/artist/songs' =>
          params['offset'] == '0'
              ? {
                  'songs': [song],
                  'total': 2,
                }
              : {
                  'songs': [
                    {...song, 'id': 31},
                  ],
                  'total': 2,
                },
        '/artist/album' => {
          'hotAlbums': [album],
        },
        '/album' => {
          'album': album,
          'songs': [song],
        },
        '/mv/url' when params['id'] == '40' => {
          'data': {'url': 'https://example.org/mv'},
        },
        _ => {'code': -462},
      };
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'code': 200, ...body}));
      await request.response.close();
    });
    SharedPreferences.setMockInitialValues({
      'api_enhanced_use_external': true,
      'api_enhanced_base_url': 'http://127.0.0.1:${server.port}',
    });
    final api = NeteaseApiService();
    await api.init();
    expect(
      (await api.searchCatalog('作品', SearchKind.song)).songs.single.id,
      '30',
    );
    expect(
      (await api.searchCatalog('歌手', SearchKind.artist)).artists.single.id,
      10,
    );
    expect(
      (await api.searchCatalog('唱片', SearchKind.album)).albums.single.name,
      '唱片',
    );
    expect(
      (await api.searchCatalog(
        '歌单',
        SearchKind.playlist,
      )).playlists.single.trackCount,
      4,
    );
    expect((await api.artistProfile(10)).bio, '简介');
    final page = await api.artistSongs(10, 0);
    expect(page.more, isTrue);
    expect((await api.artistSongs(10, 1)).more, isFalse);
    final albums = await api.artistAlbums(
      songArtists(page.songs.single).single.id,
      0,
    );
    final detail = await api.albumDetails(albums.albums.single.id);
    expect(detail.songs.single.album, '唱片');
    expect(
      await api.mvUrl(detail.songs.single.extras!['mv']),
      'https://example.org/mv',
    );
    await expectLater(
      api.mvUrl(50),
      throwsA(isA<CatalogVerificationRequired>()),
    );
  });
}
