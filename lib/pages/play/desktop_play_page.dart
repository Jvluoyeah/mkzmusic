import '../../widgets/apple_now_playing_backdrop.dart';
import '../../widgets/player_lighting.dart';
import '../catalog.dart';
import 'dart:async';
import 'dart:ui' as ui;
import '../../common/player_keys.dart';
import '../setting/player_options.dart';

import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/desktop_lyrics_service.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';
import 'package:mikazsukis_playlist/pages/play/provider.dart';
import 'package:mikazsukis_playlist/router/app_router.dart';
import 'package:mikazsukis_playlist/utils/time_utils.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:mikazsukis_playlist/widgets/lyric/mode/lyric_line.dart';
import 'package:mikazsukis_playlist/widgets/player_sheets.dart';
import 'package:mikazsukis_playlist/widgets/song_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

final playerAudioProvider = Provider((ref) => MikazsukiMusicHandler());

class DesktopPlayPage extends ConsumerStatefulWidget {
  final bool immersive;
  final VoidCallback? onClose;
  const DesktopPlayPage({super.key, this.immersive = false, this.onClose});

  @override
  ConsumerState<DesktopPlayPage> createState() => _DesktopPlayPageState();
}

class _DesktopPlayPageState extends ConsumerState<DesktopPlayPage> {
  final PageController _mobilePageController = PageController();
  int _mobilePageIndex = 0;

  @override
  void dispose() {
    _mobilePageController.dispose();
    super.dispose();
  }

  void _switchMobilePage(int index) {
    if (_mobilePageIndex == index) return;
    setState(() => _mobilePageIndex = index);
    if (_mobilePageController.hasClients) {
      _mobilePageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final appearance = ref.watch(appearanceProvider);
    final appearanceNotifier = ref.read(appearanceProvider.notifier);
    final media = ref.watch(mediaItemProvider).value;
    final playback = ref.watch(playbackStateProvider).value;
    final lyricsAsync = ref.watch(getMediaLyricProvider);
    final handler = ref.watch(playerAudioProvider);
    final isPlaying = playback?.playing ?? false;
    final width = MediaQuery.sizeOf(context).width;
    final height = MediaQuery.sizeOf(context).height;
    final landscape = height < 540 && width > height && width >= 550;
    final isWide = width >= 820;

    if (widget.immersive) {
      final url = media?.artUri?.toString() ?? '';
      final accent =
          ref.watch(dynamicColorProvider).value?.primary ?? cs.primary;
      final palette =
          ColorScheme.fromSeed(
            seedColor: accent,
            brightness: Brightness.dark,
          ).copyWith(
            primary: Colors.white,
            secondary: accent,
            onPrimary: const Color(0xff181820),
            onSurface: Colors.white,
            onSurfaceVariant: Colors.white70,
            secondaryContainer: Colors.white12,
            onSecondaryContainer: Colors.white,
          );
      final theme = appearance.appleNowPlaying
          ? buildAppleNowPlayingTheme(accent)
          : ThemeData(
              colorScheme: palette,
              useMaterial3: true,
              fontFamily: 'NotoSansSC',
            );
      return Theme(
        data: theme,
        child: Material(
          color: const Color(0xff14141b),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (appearance.appleNowPlaying)
                AppleFluidBackdrop(
                  artUrl: url,
                  accentColor: accent,
                  isPlaying: isPlaying,
                )
              else
                RepaintBoundary(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 850),
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [...previous, ?current],
                    ),
                    child: Stack(
                      key: ValueKey(url),
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: accent.withAlpha(110)),
                        if (url.isNotEmpty)
                          ImageFiltered(
                            imageFilter: ui.ImageFilter.blur(
                              sigmaX: 70,
                              sigmaY: 70,
                              tileMode: ui.TileMode.clamp,
                            ),
                            child: CachedImage(
                              imageUrl: url,
                              borderRadius: 0,
                              pWidth: 160,
                              pHeight: 160,
                            ),
                          ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0x66080612),
                                Color(0xa6090914),
                                Color(0xd9090810),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              SafeArea(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: width * .043,
                    vertical: height * .025,
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          IconButton(
                            tooltip: '退出全屏 (Esc)',
                            onPressed: () =>
                                playerKeys.onAction?.call(PlayerAction.screen),
                            icon: const Icon(
                              Icons.fullscreen_exit_rounded,
                              size: 29,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              media?.album ?? '正在播放',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (media != null && !media.id.startsWith('file:'))
                            IconButton(
                              tooltip: '喜欢歌曲',
                              onPressed: () => ref
                                  .read(likedSongsProvider.notifier)
                                  .toggleLike(media.id),
                              icon: Icon(
                                ref.watch(likedSongsProvider).contains(media.id)
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                              ),
                            ),
                          IconButton(
                            tooltip: appearance.appleNowPlaying
                                ? '关闭 Apple Music 沉浸效果'
                                : '开启 Apple Music 沉浸效果',
                            isSelected: appearance.appleNowPlaying,
                            selectedIcon: const Icon(Icons.auto_awesome_rounded),
                            onPressed: () =>
                                appearanceNotifier.setAppleNowPlaying(
                                  !appearance.appleNowPlaying,
                                ),
                            icon: const Icon(Icons.auto_awesome_outlined),
                          ),
                          IconButton(
                            tooltip: '歌词动效',
                            onPressed: () => showEffects(context),
                            icon: const Icon(Icons.motion_photos_on_outlined),
                          ),
                          IconButton(
                            tooltip: '歌词翻译',
                            isSelected: appearance.showLyricTranslation,
                            selectedIcon: const Icon(Icons.translate_rounded),
                            onPressed: () =>
                                appearanceNotifier.setShowLyricTranslation(
                                  !appearance.showLyricTranslation,
                                ),
                            icon: const Icon(
                              Icons.translate_rounded,
                              color: Colors.white54,
                            ),
                          ),
                          IconButton(
                            tooltip: '播放列表',
                            onPressed: () => showPlayQueueSheet(context),
                            icon: const Icon(Icons.queue_music_rounded),
                          ),
                          if (width > 900) ...[
                            const SizedBox(width: 16),
                            const Icon(Icons.volume_up_rounded, size: 19),
                            SizedBox(
                              width: 128,
                              child: StreamBuilder<double>(
                                stream: handler.volumeStream,
                                initialData: handler.currentVolume,
                                builder: (_, snap) => Slider(
                                  value: snap.data ?? 0,
                                  max: 100,
                                  onChanged: handler.setVolume,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(
                              flex: 4,
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 510,
                                  ),
                                  child: _CoverAndControls(
                                    immersive: true,
                                    showVolume: true,
                                    songKey: media?.id ?? 'none',
                                    mediaTitle: media?.title ?? '未在播放',
                                    mediaArtist: media?.artist ?? '请选择一首歌曲',
                                    artUrl: url,
                                    fallbackDuration:
                                        media?.duration ?? Duration.zero,
                                    isPlaying: isPlaying,
                                    handler: handler,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: width * .055),
                            Expanded(
                              flex: 5,
                              child: ShaderMask(
                                blendMode: BlendMode.dstIn,
                                shaderCallback: (rect) => const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black,
                                    Colors.black,
                                    Colors.transparent,
                                  ],
                                  stops: [0, .18, .82, 1],
                                ).createShader(rect),
                                child: _AutoScrollLyricsPanel(
                                  immersive: true,
                                  appleStyle: appearance.appleNowPlaying,
                                  lyricsAsync: lyricsAsync,
                                  handler: handler,
                                  showTranslation:
                                      appearance.showLyricTranslation,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final artUrl = media?.artUri?.toString() ?? '';
    final accent = appearance.followCoverColor
        ? (ref.watch(dynamicColorProvider).value?.primary ?? cs.primary)
        : cs.primary;
    if (!desktopPlayer || !isWide || landscape) {
      final useApple = appearance.appleNowPlaying;
      final edge = !useApple && appearance.edgeCover && artUrl.isNotEmpty;
      final colors = edge
          ? ColorScheme.fromSeed(
              seedColor: cs.primary,
              brightness: Brightness.dark,
            ).copyWith(
              primary: Colors.white,
              onPrimary: Colors.black,
              onSurface: Colors.white,
              onSurfaceVariant: Colors.white70,
              secondaryContainer: Colors.white12,
              onSecondaryContainer: Colors.white,
              primaryContainer: Colors.white24,
              onPrimaryContainer: Colors.white,
            )
          : cs;
      final mobileTheme = useApple
          ? buildAppleNowPlayingTheme(accent)
          : (edge
                ? ThemeData(colorScheme: colors, fontFamily: 'NotoSansSC')
                : Theme.of(context));
      return Theme(
        data: mobileTheme,
        child: Material(
          color: useApple ? const Color(0xFF0E1016) : colors.surface,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (useApple)
                AppleFluidBackdrop(
                  artUrl: artUrl,
                  accentColor: accent,
                  isPlaying: isPlaying,
                )
              else if (edge)
                _PhoneArtwork(
                  url: artUrl,
                  landscape: landscape,
                  lyrics: _mobilePageIndex == 1,
                ),
              Builder(
                builder: (context) {
                  if (landscape) {
                    return SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: SizedBox(
                                      width:
                                          ((MediaQuery.sizeOf(context).width -
                                                      36) /
                                                  2)
                                              .clamp(300.0, 600.0),
                                      child: Row(
                                        children: [
                                          IconButton(
                                            tooltip: '返回',
                                            onPressed: () => context.pop(),
                                            icon: const Icon(
                                              Icons.keyboard_arrow_down_rounded,
                                            ),
                                          ),
                                          const Spacer(),
                                          _styleButton(
                                            appearance,
                                            appearanceNotifier,
                                          ),
                                          IconButton(
                                            tooltip: '歌词动效',
                                            onPressed: () =>
                                                showEffects(context),
                                            icon: const Icon(
                                              Icons.motion_photos_on_outlined,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: '歌词翻译',
                                            isSelected:
                                                appearance.showLyricTranslation,
                                            onPressed: () => appearanceNotifier
                                                .setShowLyricTranslation(
                                                  !appearance
                                                      .showLyricTranslation,
                                                ),
                                            icon: const Icon(
                                              Icons.translate_rounded,
                                            ),
                                          ),
                                          if (media != null)
                                            SongMoreButton(song: media),
                                          IconButton(
                                            tooltip: '播放队列',
                                            onPressed: () =>
                                                showPlayQueueSheet(context),
                                            icon: const Icon(
                                              Icons.queue_music_rounded,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: _CoverAndControls(
                                      backdrop: edge,
                                      songKey: media?.id ?? 'none',
                                      mediaTitle: media?.title ?? '未在播放',
                                      mediaArtist: media?.artist ?? '请选择一首歌曲',
                                      artUrl: media?.artUri?.toString() ?? '',
                                      fallbackDuration:
                                          media?.duration ?? Duration.zero,
                                      isPlaying: isPlaying,
                                      handler: handler,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _AutoScrollLyricsPanel(
                                edgeCover: edge,
                                immersive: appearance.appleNowPlaying,
                                appleStyle: appearance.appleNowPlaying,
                                lyricsAsync: lyricsAsync,
                                handler: handler,
                                showTranslation:
                                    appearance.showLyricTranslation,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return _buildMobilePortraitPlayer(
                    edge: edge,
                    context: context,
                    cs: colors,
                    appearance: appearance,
                    appearanceNotifier: appearanceNotifier,
                    media: media,
                    playback: playback,
                    lyricsAsync: lyricsAsync,
                    handler: handler,
                    isPlaying: isPlaying,
                    width: width,
                  );
                },
              ),
            ],
          ),
        ),
      );
    }

    final toolbar = Builder(
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Row(
          children: [
            IconButton.filledTonal(
              tooltip: '返回',
              onPressed: widget.onClose ?? () => context.pop(),
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
            ),
            const SizedBox(width: 12),
            if (desktopPlayer) ...[
              IconButton(
                tooltip: appearance.appleNowPlaying
                    ? '关闭 Apple Music 沉浸效果'
                    : '开启 Apple Music 沉浸效果',
                icon: Icon(
                  appearance.appleNowPlaying
                      ? Icons.auto_awesome_rounded
                      : Icons.auto_awesome_outlined,
                ),
                onPressed: () {
                  final next = !appearance.appleNowPlaying;
                  appearanceNotifier.setAppleNowPlaying(next);
                  if (!next && widget.onClose != null) {
                    widget.onClose!();
                    if (GoRouter.maybeOf(context)?.state.path !=
                        AppRouter.play) {
                      context.push(AppRouter.play);
                    }
                  }
                },
              ),
              if (!appearance.appleNowPlaying)
                IconButton(
                  tooltip: appearance.edgeCover ? '切换为经典封面' : '切换为铺满封面',
                  icon: Icon(
                    appearance.edgeCover
                        ? Icons.photo_size_select_small_rounded
                        : Icons.panorama_rounded,
                  ),
                  onPressed: () =>
                      appearanceNotifier.setEdgeCover(!appearance.edgeCover),
                ),
            ],
            if (!desktopPlayer || width >= 1000)
              Text(
                '正在播放',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            // Audio Quality Switcher Pill
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: StreamBuilder<SongPlayInfo?>(
                  stream: handler.playInfoStream,
                  initialData: handler.currentPlayInfo,
                  builder: (context, snap) {
                    final info = snap.data;
                    final label = (info != null && info.url.isNotEmpty)
                        ? info.qualityBadge
                        : audioQualityShortLabel(
                            NeteaseApiService().audioLevel,
                          );
                    return ActionChip(
                      avatar: Icon(
                        Icons.high_quality_rounded,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      label: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      shape: const StadiumBorder(),
                      onPressed: () => showAudioQualitySheet(context),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: '歌词动效',
              onPressed: () => showEffects(context),
              icon: const Icon(Icons.motion_photos_on_outlined),
            ),
            if (desktopPlayer)
              IconButton(
                tooltip: '全屏播放器',
                onPressed: () => playerKeys.onAction?.call(PlayerAction.screen),
                icon: const Icon(Icons.fullscreen_rounded),
              ),
            // Translation Toggle Pill (Persisted)
            FilterChip(
              label: const Text(
                '译',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              selected: appearance.showLyricTranslation,
              showCheckmark: false,
              shape: const StadiumBorder(),
              tooltip: appearance.showLyricTranslation ? '隐藏歌词翻译' : '显示歌词翻译',
              onSelected: (v) => appearanceNotifier.setShowLyricTranslation(v),
            ),
            if (DesktopLyricsService().showSettingsOption) ...[
              const SizedBox(width: 8),
              FilterChip(
                label: const Text(
                  '词',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                selected: DesktopLyricsService().isSupported &&
                    appearance.desktopLyricsEnabled,
                showCheckmark: false,
                shape: const StadiumBorder(),
                tooltip: DesktopLyricsService().isSupported
                    ? '桌面歌词设置'
                    : '桌面歌词（当前桌面环境不可用）',
                onSelected: (_) => showDesktopLyricsSheet(context),
              ),
            ],
            const SizedBox(width: 8),
            if (media != null) SongMoreButton(song: media),
            if (media != null && !media.id.startsWith('file:')) ...[
              Builder(
                builder: (context) {
                  final liked = ref
                      .watch(likedSongsProvider)
                      .contains(media.id);
                  return IconButton.filledTonal(
                    tooltip: liked ? '取消喜欢' : '喜欢',
                    onPressed: () => ref
                        .read(likedSongsProvider.notifier)
                        .toggleLike(media.id),
                    icon: Icon(
                      liked
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      size: 19,
                      color: liked ? Colors.redAccent : null,
                    ),
                  );
                },
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: '歌曲热评',
                onPressed: () => showSongCommentsSheet(
                  context,
                  songId: media.id,
                  songTitle: media.title,
                ),
                icon: const Icon(Icons.forum_outlined, size: 19),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: '获取音频直链',
                onPressed: () => showSongDirectLinkDialog(context, media),
                icon: const Icon(Icons.link_rounded, size: 19),
              ),
              const SizedBox(width: 8),
            ],
            // Play Queue Button
            IconButton.filledTonal(
              tooltip: '播放列表',
              onPressed: () => showPlayQueueSheet(context),
              icon: const Icon(Icons.queue_music_rounded, size: 20),
            ),
          ],
        ),
      ),
    );
    final art = media?.artUri?.toString() ?? '';
    if (appearance.appleNowPlaying) {
      return Theme(
        data: buildAppleNowPlayingTheme(accent),
        child: Material(
          color: const Color(0xFF0E1016),
          child: Stack(
            fit: StackFit.expand,
            children: [
              AppleFluidBackdrop(
                artUrl: art,
                accentColor: accent,
                isPlaying: isPlaying,
              ),
              Column(
                children: [
                  toolbar,
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        width * 0.04,
                        8,
                        width * 0.04,
                        22,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 5,
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 460,
                                ),
                                child: _CoverAndControls(
                                  immersive: true,
                                  showVolume: true,
                                  songKey: media?.id ?? 'none',
                                  mediaTitle: media?.title ?? '未在播放',
                                  mediaArtist: media?.artist ?? '请选择一首歌曲',
                                  artUrl: art,
                                  fallbackDuration:
                                      media?.duration ?? Duration.zero,
                                  isPlaying: isPlaying,
                                  handler: handler,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: width * 0.04),
                          Expanded(
                            flex: 6,
                            child: ShaderMask(
                              blendMode: BlendMode.dstIn,
                              shaderCallback: (rect) => const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: [0, .14, .86, 1],
                                colors: [
                                  Colors.transparent,
                                  Colors.black,
                                  Colors.black,
                                  Colors.transparent,
                                ],
                              ).createShader(rect),
                              child: _AutoScrollLyricsPanel(
                                immersive: true,
                                appleStyle: true,
                                lyricsAsync: lyricsAsync,
                                handler: handler,
                                showTranslation:
                                    appearance.showLyricTranslation,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    if (desktopPlayer &&
        appearance.edgeCover &&
        media != null &&
        art.isNotEmpty) {
      return _EdgeCover(
        media: media,
        toolbar: toolbar,
        handler: handler,
        lyrics: lyricsAsync,
        translate: appearance.showLyricTranslation,
      );
    }

    return ColoredBox(
      color: cs.surface,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [cs.primaryContainer.withAlpha(88), cs.surface],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Column(
          children: [
            toolbar,
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 8, 28, 20),
                child: Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: _CoverAndControls(
                        songKey: media?.id ?? 'none',
                        mediaTitle: media?.title ?? '未在播放',
                        mediaArtist: media?.artist ?? '请选择一首歌曲',
                        artUrl: media?.artUri?.toString() ?? '',
                        fallbackDuration: media?.duration ?? Duration.zero,
                        isPlaying: isPlaying,
                        handler: handler,
                      ),
                    ),
                    const SizedBox(width: 32),
                    Expanded(
                      flex: 6,
                      child: ShaderMask(
                        blendMode: BlendMode.dstIn,
                        shaderCallback: (rect) => const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0, .12, .88, 1],
                          colors: [
                            Colors.transparent,
                            Colors.black,
                            Colors.black,
                            Colors.transparent,
                          ],
                        ).createShader(rect),
                        child: _AutoScrollLyricsPanel(
                          lyricsAsync: lyricsAsync,
                          handler: handler,
                          showTranslation: appearance.showLyricTranslation,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _styleButton(
    AppearanceState appearance,
    AppearanceNotifier notifier,
  ) => IconButton(
    tooltip: appearance.edgeCover ? '切换为经典封面' : '切换为铺满封面',
    onPressed: () => notifier.setEdgeCover(!appearance.edgeCover),
    icon: Icon(
      appearance.edgeCover
          ? Icons.photo_size_select_small_rounded
          : Icons.panorama_rounded,
    ),
  );

  Widget _buildMobilePortraitPlayer({
    required bool edge,
    required BuildContext context,
    required ColorScheme cs,
    required AppearanceState appearance,
    required AppearanceNotifier appearanceNotifier,
    required MediaItem? media,
    required PlaybackState? playback,
    required AsyncValue<List<LyricLine>> lyricsAsync,
    required MikazsukiMusicHandler handler,
    required bool isPlaying,
    required double width,
  }) {
    final repeatMode = playback?.repeatMode ?? AudioServiceRepeatMode.all;
    final isShuffle = playback?.shuffleMode == AudioServiceShuffleMode.all;
    final liked =
        media != null && ref.watch(likedSongsProvider).contains(media.id);
    final coverSize = (width - 76).clamp(190.0, 300.0);

    return ColoredBox(
      color: edge ? Colors.transparent : cs.surface,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        decoration: edge
            ? null
            : BoxDecoration(
                gradient: LinearGradient(
                  colors: [cs.primaryContainer.withAlpha(96), cs.surface],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
        child: SafeArea(
          minimum: EdgeInsets.only(
            bottom: (MediaQuery.sizeOf(context).height * .045).clamp(
              20.0,
              44.0,
            ),
          ),
          child: Column(
            children: [
              // Swipe-down dismissable mobile header
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragEnd: (details) {
                  if ((details.primaryVelocity ?? 0) > 260) {
                    context.pop();
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: cs.onSurfaceVariant.withAlpha(80),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      Row(
                        children: [
                          IconButton.filledTonal(
                            tooltip: '返回',
                            onPressed: () => context.pop(),
                            icon: const Icon(Icons.keyboard_arrow_down_rounded),
                          ),
                          _styleButton(appearance, appearanceNotifier),
                          Expanded(
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Container(
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    color: cs.surfaceContainerHighest.withAlpha(
                                      180,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _MobileTabPill(
                                        label: '封面',
                                        selected: _mobilePageIndex == 0,
                                        onTap: () => _switchMobilePage(0),
                                      ),
                                      _MobileTabPill(
                                        label: '歌词',
                                        selected: _mobilePageIndex == 1,
                                        onTap: () => _switchMobilePage(1),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: appearance.appleNowPlaying
                                ? '关闭 Apple Music 沉浸效果'
                                : '开启 Apple Music 沉浸效果',
                            isSelected: appearance.appleNowPlaying,
                            selectedIcon: const Icon(Icons.auto_awesome_rounded),
                            onPressed: () =>
                                appearanceNotifier.setAppleNowPlaying(
                                  !appearance.appleNowPlaying,
                                ),
                            icon: const Icon(Icons.auto_awesome_outlined),
                          ),
                          IconButton(
                            tooltip: '歌词动效',
                            onPressed: () => showEffects(context),
                            icon: const Icon(Icons.motion_photos_on_outlined),
                          ),
                          if (media != null)
                            SongMoreButton(song: media)
                          else
                            const SizedBox(width: 48),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              // Main swipeable area: Cover <-> Full Lyrics
              Expanded(
                child: PageView(
                  controller: _mobilePageController,
                  onPageChanged: (idx) =>
                      setState(() => _mobilePageIndex = idx),
                  children: [
                    // Page 0: Cover & Track Info
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        mainAxisAlignment: edge
                            ? MainAxisAlignment.end
                            : MainAxisAlignment.center,
                        crossAxisAlignment: edge
                            ? CrossAxisAlignment.start
                            : CrossAxisAlignment.center,
                        children: [
                          if (edge)
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _switchMobilePage(1),
                                child: const SizedBox.expand(),
                              ),
                            )
                          else
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: GestureDetector(
                                  onTap: () => _switchMobilePage(1),
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 360),
                                    switchInCurve: Curves.easeOutCubic,
                                    child: Container(
                                      key: ValueKey(media?.id ?? 'none'),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(28),
                                        boxShadow: [
                                          BoxShadow(
                                            color: cs.shadow.withAlpha(55),
                                            blurRadius: 28,
                                            offset: const Offset(0, 14),
                                          ),
                                        ],
                                      ),
                                      child: AlbumLight(
                                        radius: 28,
                                        playing: isPlaying,
                                        child: CachedImage(
                                          imageUrl:
                                              media?.artUri?.toString() ?? '',
                                          width: coverSize,
                                          height: coverSize,
                                          borderRadius: 28,
                                          pWidth: 600,
                                          pHeight: 600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (!edge) const SizedBox(height: 14),
                          Text(
                            media?.title ?? '未在播放',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 6),
                          _ArtistLink(
                            song: media,
                            child: Text(
                              media?.artist ?? '请选择一首歌曲',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (edge && (media?.album ?? '').isNotEmpty)
                            InkWell(
                              onTap:
                                  (media?.extras?['albumId'] as int? ?? 0) > 0
                                  ? () => openAlbum(
                                      context,
                                      media!.extras!['albumId'] as int,
                                    )
                                  : null,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 5,
                                ),
                                child: Text(
                                  media!.album!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          if (!edge && MediaQuery.sizeOf(context).height > 620)
                            GestureDetector(
                              onTap: () => _switchMobilePage(1),
                              child: Text(
                                '点击封面或左滑查看歌词',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant.withAlpha(150),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    // Page 1: Full-height Auto-Scrolling Bilingual Lyrics
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  media?.title ?? '歌词',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              FilterChip(
                                label: const Text('译'),
                                selected: appearance.showLyricTranslation,
                                showCheckmark: false,
                                onSelected:
                                    appearanceNotifier.setShowLyricTranslation,
                              ),
                            ],
                          ),
                          Expanded(
                            child: _AutoScrollLyricsPanel(
                              edgeCover: edge,
                              immersive: appearance.appleNowPlaying,
                              appleStyle: appearance.appleNowPlaying,
                              lyricsAsync: lyricsAsync,
                              handler: handler,
                              showTranslation: appearance.showLyricTranslation,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Mobile Thumb-Zone Action Strip
              if (media != null && !media.id.startsWith('file:'))
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: width < 360 ? 4 : 20,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      IconButton(
                        tooltip: liked ? '取消喜欢' : '喜欢',
                        onPressed: () => ref
                            .read(likedSongsProvider.notifier)
                            .toggleLike(media.id),
                        icon: Icon(
                          liked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: liked ? Colors.redAccent : cs.onSurfaceVariant,
                        ),
                      ),
                      IconButton(
                        tooltip: '歌曲热评',
                        onPressed: () => showSongCommentsSheet(
                          context,
                          songId: media.id,
                          songTitle: media.title,
                        ),
                        icon: Icon(
                          Icons.forum_outlined,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      StreamBuilder<SongPlayInfo?>(
                        stream: handler.playInfoStream,
                        initialData: handler.currentPlayInfo,
                        builder: (context, snap) {
                          final level = (snap.data?.level.isNotEmpty ?? false)
                              ? snap.data!.level
                              : NeteaseApiService().audioLevel;
                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => showAudioQualitySheet(context),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: cs.primaryContainer.withAlpha(150),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                audioQualityShortLabel(level),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: cs.onPrimaryContainer,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      IconButton(
                        tooltip: '下载歌曲与歌词',
                        onPressed: () async {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('正在下载《${media.title}》...'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                          final saved = await downloadSingleSong(media);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  saved != null
                                      ? '已保存《${media.title}》（含歌词）'
                                      : '下载失败：无法获取音源',
                                ),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        },
                        icon: Icon(
                          Icons.download_rounded,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      if ((media.extras?['albumId'] as int? ?? 0) > 0)
                        IconButton(
                          tooltip: '查看专辑',
                          onPressed: () => openAlbum(
                            context,
                            media.extras!['albumId'] as int,
                          ),
                          icon: Icon(
                            Icons.album_outlined,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),

              // Mobile Seek Bar & Playback Controls Dock
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: width < 360 ? 4 : 16,
                  vertical: 4,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StreamBuilder<Duration>(
                      stream: handler.positionStream,
                      initialData: handler.currentPosition,
                      builder: (context, posSnap) {
                        final pos = posSnap.data ?? Duration.zero;
                        final total = handler.currentDuration > Duration.zero
                            ? handler.currentDuration
                            : (media?.duration ?? Duration.zero);
                        final maxSec = total.inSeconds > 0
                            ? total.inSeconds.toDouble()
                            : 1.0;
                        final curSec = pos.inSeconds.toDouble().clamp(
                          0.0,
                          maxSec,
                        );
                        return Column(
                          children: [
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3.5,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 6,
                                ),
                                overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 16,
                                ),
                              ),
                              child: ProgressLight(
                                child: Slider(
                                  value: curSec,
                                  min: 0,
                                  max: maxSec,
                                  onChanged: (v) => handler.seek(
                                    Duration(seconds: v.toInt()),
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    TimeUtils.formatDuration(curSec.toInt()),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    TimeUtils.formatDuration(total.inSeconds),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          tooltip: isShuffle
                              ? '随机播放'
                              : (repeatMode == AudioServiceRepeatMode.one
                                    ? '单曲循环'
                                    : '列表循环'),
                          onPressed: () => handler.changeLoopMode(),
                          icon: Icon(
                            isShuffle
                                ? Icons.shuffle_rounded
                                : (repeatMode == AudioServiceRepeatMode.one
                                      ? Icons.repeat_one_rounded
                                      : Icons.repeat_rounded),
                            color:
                                (isShuffle ||
                                    repeatMode == AudioServiceRepeatMode.one)
                                ? cs.primary
                                : cs.onSurfaceVariant,
                          ),
                        ),
                        IconButton.filledTonal(
                          iconSize: 26,
                          onPressed: () => handler.skipToPrevious(),
                          icon: const Icon(HugeIconsSolid.previous),
                        ),
                        SizedBox(
                          width: 68,
                          height: 58,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24),
                              ),
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: () => handler.toggle(),
                            child: Icon(
                              isPlaying
                                  ? HugeIconsSolid.pause
                                  : HugeIconsSolid.play,
                              size: 28,
                            ),
                          ),
                        ),
                        IconButton.filledTonal(
                          iconSize: 26,
                          onPressed: () => handler.skipToNext(),
                          icon: const Icon(HugeIconsSolid.next),
                        ),
                        IconButton(
                          tooltip: '播放列表',
                          onPressed: () => showPlayQueueSheet(context),
                          icon: Icon(
                            Icons.playlist_play_rounded,
                            size: 26,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhoneArtwork extends StatelessWidget {
  const _PhoneArtwork({
    required this.url,
    required this.landscape,
    required this.lyrics,
  });
  final String url;
  final bool landscape, lyrics;
  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: FractionallySizedBox(
              widthFactor: landscape ? .62 : 1,
              heightFactor: landscape ? 1 : .72,
              child: CachedImage(
                imageUrl: url,
                borderRadius: 0,
                pWidth: 900,
                pHeight: 900,
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: landscape ? Alignment.centerLeft : Alignment.topCenter,
                end: landscape ? Alignment.centerRight : Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.transparent,
                  const Color(0xeb11121a),
                  const Color(0xff11121a),
                  const Color(0xff11121a),
                ],
                stops: landscape
                    ? const [0, .31, .50, .61, 1]
                    : const [0, .31, .61, .71, 1],
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black87, Colors.transparent, Colors.black54],
                stops: [0, .29, 1],
              ),
            ),
          ),
          AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 320),
            color: lyrics && !landscape
                ? const Color(0xbf101219)
                : landscape
                ? Colors.black38
                : Colors.transparent,
          ),
        ],
      ),
    );
  }
}

class _MobileTabPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _MobileTabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? cs.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
            color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _CoverAndControls extends StatelessWidget {
  final String songKey;
  final String mediaTitle;
  final String mediaArtist;
  final String artUrl;
  final Duration fallbackDuration;
  final bool isPlaying;
  final MikazsukiMusicHandler handler;

  final bool immersive;
  final bool backdrop;
  final bool showVolume;
  const _CoverAndControls({
    this.backdrop = false,
    this.immersive = false,
    this.showVolume = false,
    required this.songKey,
    required this.mediaTitle,
    required this.mediaArtist,
    required this.artUrl,
    required this.fallbackDuration,
    required this.isPlaying,
    required this.handler,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final renderVolume = showVolume && box.maxHeight >= 420;
        final coverSize = (box.maxHeight - (renderVolume ? 296 : 244)).clamp(
          0.0,
          immersive ? box.maxWidth * .91 : 260.0,
        );
        final showCover = !backdrop && coverSize >= 52;
        return SingleChildScrollView(
          clipBehavior: Clip.none,
          primary: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (showCover) ...[
                  AnimatedScale(
                    scale: isPlaying ? 1.0 : 0.94,
                    duration: const Duration(milliseconds: 360),
                    curve: Curves.easeOutBack,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 360),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(
                          scale: Tween<double>(
                            begin: 0.92,
                            end: 1.0,
                          ).animate(anim),
                          child: child,
                        ),
                      ),
                      child: Container(
                        key: ValueKey('cover_$songKey'),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(32),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(
                                immersive ? 72 : 40,
                              ),
                              blurRadius: isPlaying ? 34 : 20,
                              offset: const Offset(0, 14),
                            ),
                          ],
                        ),
                        child: AlbumLight(
                          reflectCover: !immersive && artUrl.isNotEmpty,
                          radius: 32,
                          playing: isPlaying,
                          child: CachedImage(
                            imageUrl: artUrl,
                            width: coverSize,
                            height: coverSize,
                            borderRadius: 32,
                            pWidth: 500,
                            pHeight: 500,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  child: Column(
                    key: ValueKey('meta_$songKey'),
                    children: [
                      Text(
                        mediaTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      _ArtistLink(
                        song: handler.mediaItem.value,
                        child: Text(
                          mediaArtist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: cs.onSurfaceVariant,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                StreamBuilder<Duration>(
                  stream: handler.positionStream,
                  initialData: handler.currentPosition,
                  builder: (context, posSnap) {
                    return StreamBuilder<Duration>(
                      stream: handler.durationStream,
                      initialData: handler.currentDuration,
                      builder: (context, durSnap) {
                        final pos = posSnap.data ?? Duration.zero;
                        final dur =
                            (durSnap.data ?? Duration.zero) > Duration.zero
                            ? durSnap.data!
                            : fallbackDuration;
                        final maxMs = dur.inMilliseconds > 0
                            ? dur.inMilliseconds.toDouble()
                            : 1.0;
                        final curMs = pos.inMilliseconds.toDouble().clamp(
                          0.0,
                          maxMs,
                        );
                        return Column(
                          children: [
                            ProgressLight(
                              intensity: immersive ? 1 : .34,
                              child: Slider(
                                value: curMs,
                                min: 0,
                                max: maxMs,
                                onChanged: (v) => handler.seek(
                                  Duration(milliseconds: v.round()),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    TimeUtils.formatDuration(pos.inSeconds),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    TimeUtils.formatDuration(dur.inSeconds),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton.filledTonal(
                      tooltip: '上一首',
                      onPressed: () => handler.skipToPrevious(),
                      icon: const Icon(HugeIconsSolid.previous),
                    ),
                    const SizedBox(width: 16),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutBack,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(76, 56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              isPlaying ? 18 : 28,
                            ),
                          ),
                        ),
                        onPressed: () => handler.toggle(),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          transitionBuilder: (child, anim) => ScaleTransition(
                            scale: anim,
                            child: FadeTransition(opacity: anim, child: child),
                          ),
                          child: Icon(
                            isPlaying
                                ? HugeIconsSolid.pause
                                : HugeIconsSolid.play,
                            key: ValueKey(isPlaying),
                            size: 26,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    IconButton.filledTonal(
                      tooltip: '下一首',
                      onPressed: () => handler.skipToNext(),
                      icon: const Icon(HugeIconsSolid.next),
                    ),
                  ],
                ),
                if (renderVolume) ...[
                  const SizedBox(height: 14),
                  StreamBuilder<double>(
                    stream: handler.volumeStream,
                    initialData: handler.currentVolume,
                    builder: (context, volSnap) {
                      final vol = (volSnap.data ?? 80).clamp(0.0, 100.0);
                      return StreamBuilder<PlaybackState>(
                        stream: handler.playbackState,
                        initialData: handler.playbackState.value,
                        builder: (context, pbSnap) {
                          final pb = pbSnap.data;
                          final isShuffle =
                              pb?.shuffleMode == AudioServiceShuffleMode.all;
                          final repeatMode =
                              pb?.repeatMode ?? AudioServiceRepeatMode.all;
                          return Row(
                            children: [
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: vol == 0 ? '取消静音' : '静音',
                                onPressed: () =>
                                    handler.setVolume(vol == 0 ? 80 : 0),
                                icon: Icon(
                                  vol == 0
                                      ? Icons.volume_off_rounded
                                      : (vol < 50
                                            ? Icons.volume_down_rounded
                                            : Icons.volume_up_rounded),
                                  size: 19,
                                  color: Colors.white70,
                                ),
                              ),
                              Expanded(
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 3,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 5,
                                    ),
                                    overlayShape: const RoundSliderOverlayShape(
                                      overlayRadius: 12,
                                    ),
                                  ),
                                  child: Slider(
                                    value: vol,
                                    min: 0,
                                    max: 100,
                                    onChanged: (v) => handler.setVolume(v),
                                  ),
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: isShuffle
                                    ? '随机播放'
                                    : (repeatMode == AudioServiceRepeatMode.one
                                          ? '单曲循环'
                                          : '列表循环'),
                                onPressed: () => handler.changeLoopMode(),
                                icon: Icon(
                                  isShuffle
                                      ? Icons.shuffle_rounded
                                      : (repeatMode ==
                                                AudioServiceRepeatMode.one
                                            ? Icons.repeat_one_rounded
                                            : Icons.repeat_rounded),
                                  size: 19,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _EdgeCover extends StatelessWidget {
  const _EdgeCover({
    required this.media,
    required this.toolbar,
    required this.handler,
    required this.lyrics,
    required this.translate,
  });
  final MediaItem media;
  final Widget toolbar;
  final MikazsukiMusicHandler handler;
  final AsyncValue<List<LyricLine>> lyrics;
  final bool translate;

  @override
  Widget build(BuildContext context) {
    final art = media.artUri.toString();
    final albumId =
        int.tryParse(media.extras?['albumId']?.toString() ?? '') ?? 0;
    final album = media.album?.trim() ?? '';
    final artist = media.artist?.trim() ?? '';
    const metaStyle = TextStyle(
      fontSize: 14,
      color: Colors.white70,
      fontWeight: FontWeight.w500,
    );
    final dark =
        ColorScheme.fromSeed(
          seedColor: Theme.of(context).colorScheme.primary,
          brightness: Brightness.dark,
        ).copyWith(
          onSurface: Colors.white,
          onSurfaceVariant: Colors.white,
          primary: Colors.white,
          secondaryContainer: Colors.white12,
          onSecondaryContainer: Colors.white,
        );
    return Theme(
      data: ThemeData(
        colorScheme: dark,
        fontFamily: 'NotoSansSC',
        useMaterial3: true,
      ),
      child: Material(
        color: const Color(0xff11121a),
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 480),
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [...previous, ?current],
                ),
                child: Stack(
                  key: ValueKey(art),
                  fit: StackFit.expand,
                  children: [
                    Opacity(
                      opacity: .32,
                      child: ImageFiltered(
                        imageFilter: ui.ImageFilter.blur(
                          sigmaX: 54,
                          sigmaY: 54,
                          tileMode: ui.TileMode.clamp,
                        ),
                        child: CachedImage(
                          imageUrl: art,
                          borderRadius: 0,
                          pWidth: 160,
                          pHeight: 160,
                        ),
                      ),
                    ),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: .56,
                      child: ShaderMask(
                        blendMode: BlendMode.dstIn,
                        shaderCallback: (rect) => const LinearGradient(
                          colors: [
                            Colors.black,
                            Colors.black,
                            Color(0xe6000000),
                            Color(0x38000000),
                            Colors.transparent,
                          ],
                          stops: [0, .52, .63, .82, 1],
                        ).createShader(rect),
                        child: CachedImage(
                          imageUrl: art,
                          borderRadius: 0,
                          pWidth: 1200,
                          pHeight: 1200,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xc9000000),
                    Color(0x94000000),
                    Colors.transparent,
                    Colors.transparent,
                    Color(0x35000000),
                  ],
                  stops: [0, .08, .23, .80, 1],
                ),
              ),
            ),
            Column(
              children: [
                toolbar,
                Expanded(
                  child: Row(
                    children: [
                      const Spacer(),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 20, bottom: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  30,
                                  10,
                                  8,
                                  8,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Tooltip(
                                      message: media.title,
                                      child: Text(
                                        media.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 27,
                                          height: 1.3,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        if (artist.isNotEmpty)
                                          Flexible(
                                            child: _ArtistLink(
                                              song: media,
                                              child: Text(
                                                artist,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: metaStyle,
                                              ),
                                            ),
                                          ),
                                        if (artist.isNotEmpty &&
                                            album.isNotEmpty)
                                          const Padding(
                                            padding: EdgeInsets.symmetric(
                                              horizontal: 10,
                                            ),
                                            child: Text('·', style: metaStyle),
                                          ),
                                        if (album.isNotEmpty)
                                          Flexible(
                                            child: Tooltip(
                                              message: '专辑 · $album',
                                              child: InkWell(
                                                onTap: albumId > 0
                                                    ? () => openAlbum(
                                                        context,
                                                        albumId,
                                                      )
                                                    : null,
                                                child: Text(
                                                  '专辑  $album',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: metaStyle,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: ShaderMask(
                                  blendMode: BlendMode.dstIn,
                                  shaderCallback: (rect) =>
                                      const LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        stops: [0, .16, .84, 1],
                                        colors: [
                                          Colors.transparent,
                                          Colors.black,
                                          Colors.black,
                                          Colors.transparent,
                                        ],
                                      ).createShader(rect),
                                  child: _AutoScrollLyricsPanel(
                                    edgeCover: true,
                                    lyricsAsync: lyrics,
                                    handler: handler,
                                    showTranslation: translate,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AutoScrollLyricsPanel extends StatefulWidget {
  final AsyncValue<List<LyricLine>> lyricsAsync;
  final MikazsukiMusicHandler handler;
  final bool showTranslation;

  final bool immersive;
  final bool edgeCover;
  final bool appleStyle;
  const _AutoScrollLyricsPanel({
    this.edgeCover = false,
    this.immersive = false,
    this.appleStyle = false,
    required this.lyricsAsync,
    required this.handler,
    required this.showTranslation,
  });

  @override
  State<_AutoScrollLyricsPanel> createState() => _AutoScrollLyricsPanelState();
}

class _AutoScrollLyricsPanelState extends State<_AutoScrollLyricsPanel> {
  final ScrollController _scrollController = ScrollController();
  List<GlobalKey> _lineKeys = const [];
  int _lastActiveIndex = -1;
  bool _userDragging = false;
  Timer? _resumeTimer;

  @override
  void dispose() {
    _resumeTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  int _findActiveLyricIndex(List<LyricLine> lyrics, Duration position) {
    if (lyrics.isEmpty) return -1;
    for (int i = lyrics.length - 1; i >= 0; i--) {
      if (position >= lyrics[i].timestamp) {
        return i;
      }
    }
    return 0;
  }

  void _ensureKeys(int length) {
    if (_lineKeys.length != length) {
      _lineKeys = List.generate(length, (_) => GlobalKey());
      _lastActiveIndex = -1;
    }
  }

  void _scrollToActive(int index) {
    if (_userDragging || index < 0 || index >= _lineKeys.length) return;
    if (index == _lastActiveIndex) return;
    _lastActiveIndex = index;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _userDragging || index >= _lineKeys.length) return;
      final ctx = _lineKeys[index].currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: widget.immersive ? 0.46 : .38,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _onUserScroll() {
    _userDragging = true;
    _resumeTimer?.cancel();
    _resumeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        _userDragging = false;
        _lastActiveIndex = -1;
        setState(() {});
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final large = widget.immersive;
    final base = large
        ? (MediaQuery.sizeOf(context).width * .022).clamp(22.0, 38.0)
        : widget.edgeCover
        ? (MediaQuery.sizeOf(context).width * .0175).clamp(17.0, 25.0)
        : 17.0;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return ListenableBuilder(
      listenable: playerKeys,
      builder: (_, _) => Container(
        decoration: large || widget.edgeCover
            ? null
            : BoxDecoration(
                color: cs.surfaceContainerLow.withAlpha(
                  desktopPlayer ? 80 : 180,
                ),
                borderRadius: BorderRadius.circular(28),
              ),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: widget.lyricsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(
            child: Text('暂无歌词', style: TextStyle(color: cs.onSurfaceVariant)),
          ),
          data: (lyrics) {
            if (lyrics.isEmpty) {
              return Center(
                child: Text(
                  '纯音乐或暂无歌词',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 15),
                ),
              );
            }
            _ensureKeys(lyrics.length);
            return StreamBuilder<int>(
              key: ObjectKey(lyrics),
              stream: widget.handler.positionStream
                  .map((pos) => _findActiveLyricIndex(lyrics, pos))
                  .distinct(),
              initialData: _findActiveLyricIndex(
                lyrics,
                widget.handler.currentPosition,
              ),
              builder: (context, snap) {
                final activeIdx = snap.data ?? 0;
                _scrollToActive(activeIdx);

                return NotificationListener<UserScrollNotification>(
                  onNotification: (_) {
                    _onUserScroll();
                    return false;
                  },
                  child: Scrollbar(
                    controller: _scrollController,
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      padding: EdgeInsets.symmetric(
                        vertical: widget.edgeCover
                            ? MediaQuery.sizeOf(context).height * .35
                            : large
                            ? MediaQuery.sizeOf(context).height * .39
                            : 52,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: List.generate(lyrics.length, (index) {
                          final line = lyrics[index];
                          final active = index == activeIdx;
                          final hasTrans =
                              widget.showTranslation &&
                              (line.translation?.trim().isNotEmpty ?? false);

                          return KeyedSubtree(
                            key: _lineKeys[index],
                            child: LyricMotion(
                              active: active,
                              large: large,
                              base: base,
                              appleStyle: widget.appleStyle && !_userDragging,
                              distance: (index - activeIdx).abs(),
                              effects: reduced ? const {} : playerKeys.effects,
                              text: line.text,
                              translation: hasTrans ? line.translation : null,
                              onTap: () {
                                _userDragging = false;
                                _lastActiveIndex = -1;
                                widget.handler.seek(line.timestamp);
                                _scrollToActive(index);
                              },
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class LyricMotion extends StatelessWidget {
  final bool active, large, appleStyle;
  final int distance;
  final double base;
  final Set<LyricEffect> effects;
  final String text;
  final String? translation;
  final VoidCallback onTap;
  const LyricMotion({
    super.key,
    required this.active,
    required this.large,
    this.appleStyle = false,
    this.distance = 0,
    required this.base,
    required this.effects,
    required this.text,
    this.translation,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final zoom = effects.contains(LyricEffect.zoom);
    final fade = effects.contains(LyricEffect.fade);
    final rise = effects.contains(LyricEffect.rise);
    final duration = effects.isEmpty
        ? Duration.zero
        : Duration(milliseconds: fade && active ? 850 : 340);
    // Only apply Gaussian blur to nearby visible lines (distance 1..4) so
    // off-screen lines do not allocate dozens of saveLayer GPU textures.
    final blurSigma = (appleStyle && !active && distance > 0 && distance <= 4)
        ? (distance == 1 ? 1.0 : (distance == 2 ? 1.8 : 2.5))
        : 0.0;
    final inactiveColor = appleStyle
        ? Colors.white.withValues(
            alpha: distance <= 1 ? 0.50 : (distance == 2 ? 0.36 : 0.24),
          )
        : (large
              ? Colors.white54
              : cs.onSurfaceVariant.withAlpha(fade ? 145 : 180));
    final activeColor = appleStyle
        ? Colors.white
        : (large || !desktopPlayer
              ? cs.primary
              : Color.lerp(cs.onSurface, cs.primary, .32));

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: large ? 17 : 12,
          horizontal: 12,
        ),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: active ? 1 : 0),
          duration: duration,
          curve: fade && active ? Curves.easeInOutSine : Curves.easeOutCubic,
          builder: (_, v, child) {
            final brightness = fade ? v : (active ? 1.0 : 0.0);
            Widget body = Transform.translate(
              offset: Offset(0, rise ? 5 - 9 * v : 0),
              child: Transform.scale(
                alignment: Alignment.centerLeft,
                scale: zoom ? (appleStyle ? 0.92 + .10 * v : 0.89 + .11 * v) : 1,
                child: DefaultTextStyle(
                  style: TextStyle(
                    fontFamily: 'NotoSansSC',
                    height: 1.38,
                    fontSize: base * (zoom ? 1.12 : 1),
                    shadows:
                        playerKeys.lights.contains(PlayerGlow.lyric) &&
                            brightness > 0
                        ? [
                            Shadow(
                              color: playerLight(context).withAlpha(
                                ((large || !desktopPlayer ? 160 : 56) *
                                        brightness)
                                    .round(),
                              ),
                              blurRadius: base * .70,
                            ),
                            if (large || !desktopPlayer)
                              Shadow(
                                color: cs.primary.withAlpha(
                                  (90 * brightness).round(),
                                ),
                                blurRadius: base * .23,
                              ),
                          ]
                        : null,
                    fontWeight: large ? FontWeight.w800 : FontWeight.w600,
                    color: Color.lerp(inactiveColor, activeColor, brightness),
                  ),
                  child: child!,
                ),
              ),
            );
            if (blurSigma > 0.1) {
              body = ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: blurSigma,
                  sigmaY: blurSigma,
                ),
                child: body,
              );
            }
            return body;
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(text),
              if (translation != null) ...[
                const SizedBox(height: 4),
                Text(
                  translation!,
                  style: TextStyle(
                    fontSize: base * .77,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ArtistLink extends StatelessWidget {
  final MediaItem? song;
  final Widget child;
  const _ArtistLink({required this.song, required this.child});
  @override
  Widget build(BuildContext context) {
    final s = song;
    if (s == null || s.id.startsWith('file:')) return child;
    return Tooltip(
      message: '查看歌手',
      child: InkWell(
        onTap: () => openArtist(context, s),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: child),
            const Icon(Icons.chevron_right, size: 16),
          ],
        ),
      ),
    );
  }
}
