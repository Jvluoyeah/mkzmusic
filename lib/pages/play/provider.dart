import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';
import 'package:mikazsukis_playlist/widgets/lyric/mode/lyric_line.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final getMediaLyricProvider = FutureProvider<List<LyricLine>>((ref) async {
  final id = ref.watch(mediaItemProvider.select((item) => item.value?.id));
  if (id == null || id.isEmpty) return const [];
  final cached = ref.read(upcomingLyricsProvider).take(id);
  if (cached != null && cached.isNotEmpty) return cached;
  return NeteaseApiService().songLyric(id);
});

final upcomingLyricsProvider = Provider((ref) => UpcomingLyrics());

/// Only retain the immediately following song. Failed requests can be retried.
class UpcomingLyrics {
  String? _id;
  List<LyricLine>? _lines;
  Future<void> prepare(String id) async {
    _id = id;
    _lines = null;
    final result = await NeteaseApiService().songLyric(id);
    if (_id == id) _lines = result;
  }

  List<LyricLine>? take(String id) {
    final result = id == _id ? _lines : null;
    _id = null;
    _lines = null;
    return result;
  }
}
