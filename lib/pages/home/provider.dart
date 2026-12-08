import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class HomeData {
  final List<PlaylistBrief> radarPlaylists;
  final List<PlaylistBrief> playlists;
  final List<ArtistBrief> artists;
  final List<MediaItem> dailySongs;
  final List<MediaItem> newSongs;

  const HomeData({
    required this.radarPlaylists,
    required this.playlists,
    required this.artists,
    required this.dailySongs,
    required this.newSongs,
  });

  String get heroCover => dailySongs.isNotEmpty
      ? (dailySongs.first.artUri?.toString() ?? '')
      : (radarPlaylists.isNotEmpty
          ? radarPlaylists.first.picUrl
          : (playlists.isNotEmpty ? playlists.first.picUrl : ''));
}

final newAlbumProvider = FutureProvider<HomeData>((ref) async {
  final api = NeteaseApiService();
  final results = await Future.wait([
    api.radarPlaylists(),
    api.recommendPlaylists(),
    api.topArtists(limit: 12),
    api.recommendSongs(),
    api.personalizedNewSongs(limit: 20),
  ]);
  final radars = results[0] as List<PlaylistBrief>;
  final allRec = results[1] as List<PlaylistBrief>;
  final radarIds = radars.map((e) => e.id).toSet();
  // Merge radar playlists into discovery cleanly without duplicating inside general recommend
  final dedupedRec = [
    ...allRec.where((p) => !radarIds.contains(p.id)),
  ];
  return HomeData(
    radarPlaylists: radars,
    playlists: dedupedRec.isNotEmpty ? dedupedRec : allRec,
    artists: results[2] as List<ArtistBrief>,
    dailySongs: results[3] as List<MediaItem>,
    newSongs: results[4] as List<MediaItem>,
  );
});

final recommendSongsProvider = FutureProvider<List<MediaItem>>((ref) async {
  return NeteaseApiService().recommendSongs();
});
