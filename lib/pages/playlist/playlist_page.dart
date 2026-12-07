import 'package:bujuan_music/common/bujuan_music_handler.dart';
import 'package:bujuan_music/pages/main/provider.dart';
import 'package:bujuan_music/pages/playlist/provider.dart';
import 'package:bujuan_music/utils/time_utils.dart';
import 'package:bujuan_music/widgets/cache_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class PlaylistPage extends ConsumerWidget {
  final int id;

  const PlaylistPage(this.id, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(playlistDetailProvider(id));
    final playingMedia = ref.watch(mediaItemProvider).value;
    final cs = Theme.of(context).colorScheme;

    return detailAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('加载歌单失败: $err', style: TextStyle(color: cs.error)),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: () => ref.invalidate(playlistDetailProvider(id)),
              child: const Text('重试'),
            ),
          ],
        ),
      ),
      data: (data) {
        final pl = data.playlist;
        final tracks = data.medias;
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Container(
                margin: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      data.color.withAlpha(55),
                      cs.surfaceContainerLow,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IconButton.filledTonal(
                      onPressed: () => context.pop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        CachedImage(
                          imageUrl: pl.picUrl,
                          width: 148,
                          height: 148,
                          borderRadius: 22,
                          pWidth: 400,
                          pHeight: 400,
                        ),
                        const SizedBox(width: 22),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                pl.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              if (pl.description.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  pl.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: cs.onSurfaceVariant,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  FilledButton.icon(
                                    onPressed: tracks.isEmpty
                                        ? null
                                        : () => BujuanMusicHandler().updateQueue(
                                              tracks,
                                              index: 0,
                                              queueName: 'playlist-$id',
                                            ),
                                    icon: const Icon(HugeIconsSolid.play, size: 17),
                                    label: Text('播放全部 (${tracks.length})'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              sliver: SliverList.separated(
                itemCount: tracks.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final song = tracks[index];
                  final isCurrent = playingMedia?.id == song.id;
                  return Material(
                    color: isCurrent
                        ? cs.primaryContainer.withAlpha(140)
                        : cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(18),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                      leading: SizedBox(
                        width: 82,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 26,
                              child: Text(
                                '${index + 1}',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: isCurrent
                                      ? cs.primary
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            CachedImage(
                              imageUrl: song.artUri?.toString() ?? '',
                              width: 44,
                              height: 44,
                              borderRadius: 12,
                              pWidth: 140,
                              pHeight: 140,
                            ),
                          ],
                        ),
                      ),
                      title: Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: isCurrent ? cs.primary : null,
                        ),
                      ),
                      subtitle: Text(
                        song.artist ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Text(
                        TimeUtils.formatDuration(
                          (song.duration ?? Duration.zero).inSeconds,
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      onTap: () => BujuanMusicHandler().updateQueue(
                        tracks,
                        index: index,
                        queueName: 'playlist-$id',
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
