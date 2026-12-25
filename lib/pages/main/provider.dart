import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/common/values/app_config.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nb_utils/nb_utils.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../common/mikazsuki_music_handler.dart';
import '../../common/theme_settings.dart';

part 'provider.g.dart';

@riverpod
class ThemeModeNotifier extends _$ThemeModeNotifier {
  @override
  ThemeMode build() => getBoolAsync(AppConfig.isDarkTheme, defaultValue: false)
      ? ThemeMode.dark
      : ThemeMode.light;

  void setTheme(ThemeMode mode) {
    state = mode;
  }

  void toggleTheme() {
    state = state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
  }
}

@riverpod
class DyColorNotifier extends _$DyColorNotifier {
  @override
  Color build() => Colors.white;

  void setColor(Color color) {
    state = color;
  }
}

@riverpod
class BackgroundModeNotifier extends _$BackgroundModeNotifier {
  @override
  String build() => getStringAsync(AppConfig.backgroundPath, defaultValue: '');

  void changeBackground(String background) {
    state = background;
  }
}

@riverpod
class CurrentIndex extends _$CurrentIndex {
  @override
  int build() => 0; // 初始值

  void setIndex(int index) {
    state = index; // 修改值
  }
}

@riverpod
class BoxPanelDetailData extends _$BoxPanelDetailData {
  @override
  double build() => 0;

  void updatePanelDetail(double newValue) {
    state = newValue;
  }
}

@riverpod
class MediaImageColor extends _$MediaImageColor {
  @override
  Color build() => Color(0XFF1ED760).withAlpha(100);

  void updateColor(Color color) {
    state = color;
  }
}

@riverpod
class CurrentRouterPath extends _$CurrentRouterPath {
  @override
  String build() => '/';

  void updatePanelDetail(String newValue) {
    if (state != newValue) {
      state = newValue;
    }
  }
}

@riverpod
Stream<MediaItem?> mediaItem(Ref ref) {
  return MikazsukiMusicHandler().mediaItem.stream;
}

@riverpod
Stream<List<MediaItem>> mediaList(Ref ref) {
  return MikazsukiMusicHandler().queue.stream;
}

@riverpod
Future<ColorScheme> dynamicColor(Ref ref) async {
  final artUrl = ref.watch(
    mediaItemProvider.select((value) => value.value?.artUri?.toString() ?? ''),
  );
  if (artUrl.isEmpty) {
    final seed = ref.watch(appearanceProvider.select((a) => a.seedColor));
    return ColorScheme.fromSeed(seedColor: seed, primary: seed);
  }
  var colorScheme = await ColorScheme.fromImageProvider(
    provider: buildCachedImageProvider(artUrl, pWidth: 100, pHeight: 100),
  );
  return colorScheme;
}

@riverpod
Stream<PlaybackState?> playbackState(Ref ref) {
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
}
