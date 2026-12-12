import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';

void main() {
  group('NetEase public catalog', () {
    final api = NeteaseApiService();
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await api.init();
    });
    test('typed cloud search', () async {
      for (final kind in SearchKind.values) {
        final result = await api.searchCatalog('周杰伦', kind, limit: 5);
        expect(result.length, greaterThan(0), reason: kind.name);
      }
    });
    test('profile', () async {
      final artist = await api.artistProfile(6452);
      expect(artist.id, 6452);
      expect(artist.bio, isNotEmpty);
    });
    test('artist songs', () async {
      final page = await api.artistSongs(6452, 0);
      expect(page.songs, isNotEmpty);
      expect(songArtists(page.songs.first), isNotEmpty);
      expect(page.more, isTrue);
      final next = await api.artistSongs(6452, page.songs.length);
      expect(next.songs.first.id, isNot(page.songs.first.id));
    });
    test('albums and tracks', () async {
      final page = await api.artistAlbums(6452, 0);
      expect(page.albums, isNotEmpty);
      final detail = await api.albumDetails(page.albums.first.id);
      expect(detail.songs, isNotEmpty);
      expect(detail.songs.first.extras?['albumId'], page.albums.first.id);
    });
    test('video', () async {
      expect(await api.mvUrl(5436712), startsWith('https://'));
    });
  }, skip: !const bool.fromEnvironment('LIVE_CATALOG'));
}
