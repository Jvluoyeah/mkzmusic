import 'package:bujuan_music/common/netease_api_service.dart';
import 'package:bujuan_music/pages/main/provider.dart';
import 'package:bujuan_music/widgets/lyric/mode/lyric_line.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final getMediaLyricProvider = FutureProvider<List<LyricLine>>((ref) async {
  final mediaItem = ref.watch(mediaItemProvider).value;
  if (mediaItem == null || mediaItem.id.isEmpty) return const [];
  return NeteaseApiService().songLyric(mediaItem.id);
});
