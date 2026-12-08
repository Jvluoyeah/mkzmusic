import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class PlaylistData {
  final PlaylistBrief playlist;
  final List<MediaItem> medias;
  final Color color;

  const PlaylistData(this.playlist, this.medias, this.color);
}

final playlistDetailProvider =
    FutureProvider.family<PlaylistData, int>((ref, id) async {
  final detail = await NeteaseApiService().playlistDetail(id);
  Color accent = const Color(0xFF1ED760);
  if (detail.playlist.picUrl.isNotEmpty) {
    try {
      final scheme = await ColorScheme.fromImageProvider(
        provider: buildCachedImageProvider(
          detail.playlist.picUrl,
          pWidth: 100,
          pHeight: 100,
        ),
      );
      accent = scheme.primary;
    } catch (_) {}
  }
  return PlaylistData(detail.playlist, detail.tracks, accent);
});
