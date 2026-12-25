import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../common/mikazsuki_music_handler.dart';
import '../../common/theme_settings.dart';
import '../../widgets/cache_image.dart';

class CurrentRouterPath extends Notifier<String> {
  @override
  String build() => '/';

  void setPath(String newValue) {
    if (state != newValue) {
      state = newValue;
    }
  }
}

final currentRouterPathProvider =
    NotifierProvider.autoDispose<CurrentRouterPath, String>(
      CurrentRouterPath.new,
    );

final mediaItemProvider = StreamProvider.autoDispose<MediaItem?>((ref) {
  return MikazsukiMusicHandler().mediaItem.stream;
});

final dynamicColorProvider = FutureProvider.autoDispose<ColorScheme>((
  ref,
) async {
  final artUrl = ref.watch(
    mediaItemProvider.select((value) => value.value?.artUri?.toString() ?? ''),
  );
  if (artUrl.isEmpty) {
    final seed = ref.watch(appearanceProvider.select((a) => a.seedColor));
    return ColorScheme.fromSeed(seedColor: seed, primary: seed);
  }
  return ColorScheme.fromImageProvider(
    provider: buildCachedImageProvider(artUrl, pWidth: 100, pHeight: 100),
  );
});

final playbackStateProvider = StreamProvider.autoDispose<PlaybackState?>((ref) {
  // Progress and buffering have dedicated streams. Page shells only need controls.
  final handler = MikazsukiMusicHandler();
  bool lastDice = handler.diceEnabled;
  return handler.playbackState.stream.distinct((a, b) {
    final curDice = handler.diceEnabled;
    final same =
        a.playing == b.playing &&
        a.repeatMode == b.repeatMode &&
        a.shuffleMode == b.shuffleMode &&
        a.processingState == b.processingState &&
        a.queueIndex == b.queueIndex &&
        curDice == lastDice;
    lastDice = curDice;
    return same;
  });
});
