import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../common/theme_settings.dart';
import '../pages/catalog.dart';
import '../pages/home/provider.dart';
import 'cache_image.dart';

class PopularArtists extends ConsumerStatefulWidget {
  final bool expanded;
  const PopularArtists({super.key, this.expanded = false});
  @override
  ConsumerState<PopularArtists> createState() => _PopularArtistsState();
}

class _PopularArtistsState extends ConsumerState<PopularArtists> {
  int offset = 0;
  @override
  Widget build(BuildContext context) {
    final showHotArtists = ref.watch(
      appearanceProvider.select((a) => a.showHotArtists),
    );
    if (!showHotArtists) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final artists = ref.watch(popularArtistsProvider);
    return artists.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, _) => Center(
        child: TextButton.icon(
          onPressed: () => ref.invalidate(popularArtistsProvider),
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('重新加载热门歌手'),
        ),
      ),
      data: (list) {
        if (list.isEmpty) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, constraints) {
            final count = (constraints.maxWidth / 78)
                .floor()
                .clamp(1, 10)
                .clamp(1, list.length);
            final rows =
                widget.expanded && list.length >= count * 2 && count < 8
                ? 2
                : 1;
            final pageSize = count * rows;
            final side = (constraints.maxWidth / count - 16).clamp(40.0, 84.0);
            return Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '热门歌手',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (list.length > pageSize)
                      TextButton.icon(
                        onPressed: () => setState(
                          () => offset = (offset + pageSize) % list.length,
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('换一批'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                for (int row = 0; row < rows; row++)
                  Row(
                    children: List.generate(count, (index) {
                      final artist =
                          list[(index + row * count + offset) % list.length];
                      final cs = theme.colorScheme;
                      final fallback = CircleAvatar(
                        radius: side / 2,
                        backgroundColor: [
                          cs.primaryContainer,
                          cs.secondaryContainer,
                          cs.tertiaryContainer,
                        ][artist.id % 3],
                        foregroundColor: [
                          cs.onPrimaryContainer,
                          cs.onSecondaryContainer,
                          cs.onTertiaryContainer,
                        ][artist.id % 3],
                        child: Text(artist.name.characters.firstOrNull ?? '♪'),
                      );
                      return Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => openArtistProfile(context, artist),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 6,
                              horizontal: 3,
                            ),
                            child: Column(
                              children: [
                                if (artist.picUrl.isEmpty)
                                  fallback
                                else
                                  CachedImage(
                                    errorWidget: fallback,
                                    imageUrl: artist.picUrl,
                                    width: side,
                                    height: side,
                                    borderRadius: side / 2,
                                    pWidth: 180,
                                    pHeight: 180,
                                  ),
                                const SizedBox(height: 8),
                                Text(
                                  artist.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelLarge,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}
