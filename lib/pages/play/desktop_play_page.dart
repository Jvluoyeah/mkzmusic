import '../catalog.dart';
import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/desktop_lyrics_service.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';
import 'package:mikazsukis_playlist/pages/play/provider.dart';
import 'package:mikazsukis_playlist/utils/time_utils.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:mikazsukis_playlist/widgets/lyric/mode/lyric_line.dart';
import 'package:mikazsukis_playlist/widgets/player_sheets.dart';
import 'package:mikazsukis_playlist/widgets/song_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class DesktopPlayPage extends ConsumerStatefulWidget {
  const DesktopPlayPage({super.key});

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
    final handler = MikazsukiMusicHandler();
    final isPlaying = playback?.playing ?? false;
    final width = MediaQuery.sizeOf(context).width;
    final height = MediaQuery.sizeOf(context).height;
    final landscape = height < 540 && width > height && width >= 550;
    final isWide = width >= 820;

    if (landscape) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: '返回',
                          onPressed: () => context.pop(),
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: '歌词翻译',
                          isSelected: appearance.showLyricTranslation,
                          onPressed: () =>
                              appearanceNotifier.setShowLyricTranslation(
                                !appearance.showLyricTranslation,
                              ),
                          icon: const Icon(Icons.translate_rounded),
                        ),
                        if (media != null) SongMoreButton(song: media),
                        IconButton(
                          tooltip: '播放队列',
                          onPressed: () => showPlayQueueSheet(context),
                          icon: const Icon(Icons.queue_music_rounded),
                        ),
                      ],
                    ),
                    Expanded(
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
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _AutoScrollLyricsPanel(
                  lyricsAsync: lyricsAsync,
                  handler: handler,
                  showTranslation: appearance.showLyricTranslation,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (!isWide) {
      return _buildMobilePortraitPlayer(
        context: context,
        cs: cs,
        appearance: appearance,
        appearanceNotifier: appearanceNotifier,
        media: media,
        playback: playback,
        lyricsAsync: lyricsAsync,
        handler: handler,
        isPlaying: isPlaying,
        width: width,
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Row(
                children: [
                  IconButton.filledTonal(
                    tooltip: '返回',
                    onPressed: () => context.pop(),
                    icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '正在播放',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  // Audio Quality Switcher Pill
                  StreamBuilder<SongPlayInfo?>(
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
                          color: cs.primary,
                        ),
                        label: Text(
                          label,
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
                  const SizedBox(width: 8),
                  // Translation Toggle Pill (Persisted)
                  FilterChip(
                    label: const Text(
                      '译',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: appearance.showLyricTranslation,
                    showCheckmark: false,
                    shape: const StadiumBorder(),
                    tooltip: appearance.showLyricTranslation
                        ? '隐藏歌词翻译'
                        : '显示歌词翻译',
                    onSelected: (v) =>
                        appearanceNotifier.setShowLyricTranslation(v),
                  ),
                  if (DesktopLyricsService().isSupported) ...[
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text(
                        '词',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      selected: appearance.desktopLyricsEnabled,
                      showCheckmark: false,
                      shape: const StadiumBorder(),
                      tooltip: '桌面歌词设置',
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
                      child: _AutoScrollLyricsPanel(
                        lyricsAsync: lyricsAsync,
                        handler: handler,
                        showTranslation: appearance.showLyricTranslation,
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

  Widget _buildMobilePortraitPlayer({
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
      color: cs.surface,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [cs.primaryContainer.withAlpha(96), cs.surface],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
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
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHighest.withAlpha(180),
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
                          const Spacer(),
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
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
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
                                    child: CachedImage(
                                      imageUrl: media?.artUri?.toString() ?? '',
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
                          const SizedBox(height: 24),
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
                          const SizedBox(height: 10),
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
                      child: Stack(
                        children: [
                          _AutoScrollLyricsPanel(
                            lyricsAsync: lyricsAsync,
                            handler: handler,
                            showTranslation: appearance.showLyricTranslation,
                          ),
                          Positioned(
                            top: 10,
                            right: 10,
                            child: FilterChip(
                              label: const Text(
                                '译',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              selected: appearance.showLyricTranslation,
                              showCheckmark: false,
                              shape: const StadiumBorder(),
                              onSelected: (v) =>
                                  appearanceNotifier.setShowLyricTranslation(v),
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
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
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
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
                              child: Slider(
                                value: curSec,
                                min: 0,
                                max: maxSec,
                                onChanged: (v) =>
                                    handler.seek(Duration(seconds: v.toInt())),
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

  const _CoverAndControls({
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
        final coverSize = (box.maxHeight - 244).clamp(0.0, 260.0);
        final showCover = coverSize >= 52;
        return SingleChildScrollView(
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
                              color: cs.primary.withAlpha(isPlaying ? 55 : 22),
                              blurRadius: isPlaying ? 34 : 20,
                              offset: const Offset(0, 14),
                            ),
                          ],
                        ),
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
                            Slider(
                              value: curMs,
                              min: 0,
                              max: maxMs,
                              onChanged: (v) => handler.seek(
                                Duration(milliseconds: v.round()),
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
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AutoScrollLyricsPanel extends StatefulWidget {
  final AsyncValue<List<LyricLine>> lyricsAsync;
  final MikazsukiMusicHandler handler;
  final bool showTranslation;

  const _AutoScrollLyricsPanel({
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
          alignment: 0.38,
          duration: const Duration(milliseconds: 420),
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
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow.withAlpha(180),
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
          return StreamBuilder<Duration>(
            stream: widget.handler.positionStream,
            initialData: widget.handler.currentPosition,
            builder: (context, snap) {
              final pos = snap.data ?? Duration.zero;
              final activeIdx = _findActiveLyricIndex(lyrics, pos);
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
                    padding: const EdgeInsets.symmetric(vertical: 52),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: List.generate(lyrics.length, (index) {
                        final line = lyrics[index];
                        final active = index == activeIdx;
                        final hasTrans =
                            widget.showTranslation &&
                            (line.translation?.trim().isNotEmpty ?? false);

                        return AnimatedContainer(
                          key: _lineKeys[index],
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          decoration: BoxDecoration(
                            color: active
                                ? cs.primaryContainer.withAlpha(70)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              _userDragging = false;
                              _lastActiveIndex = -1;
                              widget.handler.seek(line.timestamp);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 9,
                                horizontal: 14,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  AnimatedDefaultTextStyle(
                                    duration: const Duration(milliseconds: 260),
                                    curve: Curves.easeOutCubic,
                                    style: TextStyle(
                                      fontFamily: 'NotoSansSC',
                                      fontSize: active ? 20.5 : 15,
                                      height: 1.4,
                                      fontWeight: active
                                          ? FontWeight.w800
                                          : FontWeight.w400,
                                      color: active
                                          ? cs.primary
                                          : cs.onSurfaceVariant.withAlpha(180),
                                    ),
                                    child: Text(line.text),
                                  ),
                                  if (hasTrans) ...[
                                    const SizedBox(height: 3),
                                    AnimatedDefaultTextStyle(
                                      duration: const Duration(
                                        milliseconds: 260,
                                      ),
                                      curve: Curves.easeOutCubic,
                                      style: TextStyle(
                                        fontFamily: 'NotoSansSC',
                                        fontSize: active ? 14 : 12.5,
                                        height: 1.35,
                                        fontWeight: active
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: active
                                            ? cs.onSurface.withAlpha(225)
                                            : cs.onSurfaceVariant.withAlpha(
                                                135,
                                              ),
                                      ),
                                      child: Text(line.translation!),
                                    ),
                                  ],
                                ],
                              ),
                            ),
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
