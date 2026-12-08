import 'dart:async';

import 'package:bujuan_music/common/bujuan_music_handler.dart';
import 'package:bujuan_music/common/netease_api_service.dart';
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

class DesktopPlayPage extends ConsumerStatefulWidget {
  const DesktopPlayPage({super.key});

  @override
  ConsumerState<DesktopPlayPage> createState() => _DesktopPlayPageState();
}

class _DesktopPlayPageState extends ConsumerState<DesktopPlayPage> {
  bool _showTranslation = true;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final media = ref.watch(mediaItemProvider).value;
    final playback = ref.watch(playbackStateProvider).value;
    final lyricsAsync = ref.watch(getMediaLyricProvider);
    final handler = BujuanMusicHandler();
    final isPlaying = playback?.playing ?? false;
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 820;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            cs.primaryContainer.withAlpha(85),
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
                // Translation Toggle Pill
                FilterChip(
                  label: const Text(
                    '译',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  selected: _showTranslation,
                  showCheckmark: false,
                  shape: const StadiumBorder(),
                  tooltip: _showTranslation ? '隐藏歌词翻译' : '显示歌词翻译',
                  onSelected: (v) => setState(() => _showTranslation = v),
                ),
                const SizedBox(width: 8),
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
                            showTranslation: _showTranslation,
                          ),
                        ),
                      ],
                    )
                  : SingleChildScrollView(
                      child: Column(
                        children: [
                          _CoverAndControls(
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
                              showTranslation: _showTranslation,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CoverAndControls extends StatelessWidget {
  final String mediaTitle;
  final String mediaArtist;
  final String artUrl;
  final Duration fallbackDuration;
  final bool isPlaying;
  final BujuanMusicHandler handler;

  const _CoverAndControls({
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
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            boxShadow: [
              BoxShadow(
                color: cs.shadow.withAlpha(45),
                blurRadius: 28,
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
        const SizedBox(height: 22),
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
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(72, 56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(isPlaying ? 18 : 28),
                ),
              ),
              onPressed: () => handler.toggle(),
              child: Icon(
                isPlaying ? HugeIconsSolid.pause : HugeIconsSolid.play,
                size: 26,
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
          duration: const Duration(milliseconds: 360),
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
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: List.generate(lyrics.length, (index) {
                        final line = lyrics[index];
                        final active = index == activeIdx;
                        final hasTrans = widget.showTranslation &&
                            (line.translation?.trim().isNotEmpty ?? false);

                        return Container(
                          key: _lineKeys[index],
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              _userDragging = false;
                              _lastActiveIndex = -1;
                              widget.handler.seek(line.timestamp);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 8,
                                horizontal: 12,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  AnimatedDefaultTextStyle(
                                    duration: const Duration(milliseconds: 220),
                                    style: TextStyle(
                                      fontFamily: 'NotoSansSC',
                                      fontSize: active ? 20 : 15,
                                      height: 1.4,
                                      fontWeight: active
                                          ? FontWeight.w800
                                          : FontWeight.w400,
                                      color: active
                                          ? cs.primary
                                          : cs.onSurfaceVariant.withAlpha(185),
                                    ),
                                    child: Text(line.text),
                                  ),
                                  if (hasTrans) ...[
                                    const SizedBox(height: 3),
                                    AnimatedDefaultTextStyle(
                                      duration:
                                          const Duration(milliseconds: 220),
                                      style: TextStyle(
                                        fontFamily: 'NotoSansSC',
                                        fontSize: active ? 14 : 12.5,
                                        height: 1.35,
                                        fontWeight: active
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: active
                                            ? cs.onSurface.withAlpha(220)
                                            : cs.onSurfaceVariant
                                                .withAlpha(140),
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
