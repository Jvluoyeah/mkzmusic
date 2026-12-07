import 'package:bujuan_music/common/bujuan_music_handler.dart';
import 'package:bujuan_music/pages/main/provider.dart';
import 'package:bujuan_music/pages/play/provider.dart';
import 'package:bujuan_music/utils/time_utils.dart';
import 'package:bujuan_music/widgets/cache_image.dart';
import 'package:bujuan_music/widgets/lyric/mode/lyric_line.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class DesktopPlayPage extends ConsumerWidget {
  const DesktopPlayPage({super.key});

  int _findActiveLyricIndex(List<LyricLine> lyrics, Duration position) {
    for (int i = lyrics.length - 1; i >= 0; i--) {
      if (position >= lyrics[i].timestamp) {
        return i;
      }
    }
    return 0;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
                          child: _LyricsPanel(
                            lyricsAsync: lyricsAsync,
                            handler: handler,
                            findActiveIndex: _findActiveLyricIndex,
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
                            height: 280,
                            child: _LyricsPanel(
                              lyricsAsync: lyricsAsync,
                              handler: handler,
                              findActiveIndex: _findActiveLyricIndex,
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
                color: cs.shadow.withAlpha(40),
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
              onPressed: () => handler.skipToNext(),
              icon: const Icon(HugeIconsSolid.next),
            ),
          ],
        ),
      ],
    );
  }
}

class _LyricsPanel extends StatelessWidget {
  final AsyncValue<List<LyricLine>> lyricsAsync;
  final BujuanMusicHandler handler;
  final int Function(List<LyricLine>, Duration) findActiveIndex;

  const _LyricsPanel({
    required this.lyricsAsync,
    required this.handler,
    required this.findActiveIndex,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow.withAlpha(180),
        borderRadius: BorderRadius.circular(28),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: lyricsAsync.when(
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
          return StreamBuilder<Duration>(
            stream: handler.positionStream,
            initialData: handler.currentPosition,
            builder: (context, snap) {
              final pos = snap.data ?? Duration.zero;
              final activeIdx = findActiveIndex(lyrics, pos);
              return ListView.builder(
                itemCount: lyrics.length,
                itemBuilder: (context, index) {
                  final line = lyrics[index];
                  final active = index == activeIdx;
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => handler.seek(line.timestamp),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 12,
                      ),
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 220),
                        style: TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: active ? 20 : 15,
                          fontWeight:
                              active ? FontWeight.w800 : FontWeight.w400,
                          color: active
                              ? cs.primary
                              : cs.onSurfaceVariant.withAlpha(170),
                        ),
                        child: Text(line.text),
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
