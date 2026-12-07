import 'package:audio_service/audio_service.dart';
import 'package:bujuan_music/common/netease_api_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class HomeData {
  final List<PlaylistBrief> playlists;
  final List<ArtistBrief> artists;
  final List<MediaItem> dailySongs;
  final List<MediaItem> newSongs;

  const HomeData({
    required this.playlists,
    required this.artists,
    required this.dailySongs,
    required this.newSongs,
  });

  String get heroCover =>
      dailySongs.isNotEmpty
          ? (dailySongs.first.artUri?.toString() ?? '')
          : (playlists.isNotEmpty ? playlists.first.picUrl : '');
}

final newAlbumProvider = FutureProvider<HomeData>((ref) async {
  final api = NeteaseApiService();
  final results = await Future.wait([
    api.recommendPlaylists(),
    api.topArtists(limit: 12),
    api.recommendSongs(),
    api.personalizedNewSongs(limit: 20),
  ]);
  return HomeData(
    playlists: results[0] as List<PlaylistBrief>,
    artists: results[1] as List<ArtistBrief>,
    dailySongs: results[2] as List<MediaItem>,
    newSongs: results[3] as List<MediaItem>,
  );
});

final recommendSongsProvider = FutureProvider<List<MediaItem>>((ref) async {
  return NeteaseApiService().recommendSongs();
});
