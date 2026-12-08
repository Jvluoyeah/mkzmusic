import 'dart:async';

import 'package:bujuan_music/common/bujuan_music_handler.dart';
import 'package:bujuan_music/common/desktop_lyrics_service.dart';
import 'package:bujuan_music/common/netease_api_service.dart';
import 'package:bujuan_music/common/theme_settings.dart';
import 'package:bujuan_music/pages/main/provider.dart';
import 'package:bujuan_music/pages/play/provider.dart';
import 'package:bujuan_music/utils/time_utils.dart';
import 'package:bujuan_music/widgets/cache_image.dart';
import 'package:bujuan_music/widgets/lyric/mode/lyric_line.dart';
import 'package:bujuan_music/widgets/player_sheets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class DesktopPlayPage extends ConsumerWidget {
  const DesktopPlayPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final appearance = ref.watch(appearanceProvider);
    final appearanceNotifier = ref.read(appearanceProvider.notifier);
    final media = ref.watch(mediaItemProvider).value;
    final playback = ref.watch(playbackStateProvider).value;
    final lyricsAsync = ref.watch(getMediaLyricProvider);
    final handler = BujuanMusicHandler();
    final isPlaying = playback?.playing ?? false;
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 820;

    return ColoredBox(
      color: cs.surface,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              cs.primaryContainer.withAlpha(88),
              cs.surface,
            ],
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
                        : audioQualityShortLabel(NeteaseApiService().audioLevel);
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
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  selected: appearance.showLyricTranslation,
                  showCheckmark: false,
                  shape: const StadiumBorder(),
                  tooltip:
                      appearance.showLyricTranslation ? '隐藏歌词翻译' : '显示歌词翻译',
                  onSelected: (v) =>
                      appearanceNotifier.setShowLyricTranslation(v),
                ),
                if (DesktopLyricsService().isSupported) ...[
                  const SizedBox(width: 8),
                  FilterChip(
                    label: const Text(
                      '词',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    selected: appearance.desktopLyricsEnabled,
                    showCheckmark: false,
                    shape: const StadiumBorder(),
                    tooltip: '桌面歌词设置',
                    onSelected: (_) => showDesktopLyricsSheet(context),
                  ),
                ],
                const SizedBox(width: 8),
                if (media != null) ...[
                  Builder(
                    builder: (context) {
                      final liked =
                          ref.watch(likedSongsProvider).contains(media.id);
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
              child: isWide
                  ? Row(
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
                    )
                  : SingleChildScrollView(
                      child: Column(
                        children: [
                          _CoverAndControls(
                            songKey: media?.id ?? 'none',
                            mediaTitle: media?.title ?? '未在播放',
                            mediaArtist: media?.artist ?? '请选择一首歌曲',
                            artUrl: media?.artUri?.toString() ?? '',
                            fallbackDuration: media?.duration ?? Duration.zero,
                            isPlaying: isPlaying,
                            handler: handler,
                          ),
                          const SizedBox(height: 24),
                          SizedBox(
                            height: 320,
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
          ),
        ],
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
  final BujuanMusicHandler handler;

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
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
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
                scale: Tween<double>(begin: 0.92, end: 1.0).animate(anim),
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
                width: 260,
                height: 260,
                borderRadius: 32,
                pWidth: 500,
                pHeight: 500,
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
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
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 6),
              Text(
                mediaArtist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 14),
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
                final dur = (durSnap.data ?? Duration.zero) > Duration.zero
                    ? durSnap.data!
                    : fallbackDuration;
                final maxMs = dur.inMilliseconds > 0
                    ? dur.inMilliseconds.toDouble()
                    : 1.0;
                final curMs = pos.inMilliseconds.toDouble().clamp(0.0, maxMs);
                return Column(
                  children: [
                    Slider(
                      value: curMs,
                      min: 0,
                      max: maxMs,
                      onChanged: (v) =>
                          handler.seek(Duration(milliseconds: v.round())),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                    borderRadius: BorderRadius.circular(isPlaying ? 18 : 28),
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
                    isPlaying ? HugeIconsSolid.pause : HugeIconsSolid.play,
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
    );
  }
}

class _AutoScrollLyricsPanel extends StatefulWidget {
  final AsyncValue<List<LyricLine>> lyricsAsync;
  final BujuanMusicHandler handler;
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
                        final hasTrans = widget.showTranslation &&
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
                                      duration:
                                          const Duration(milliseconds: 260),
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
                                            : cs.onSurfaceVariant
                                                .withAlpha(135),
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
