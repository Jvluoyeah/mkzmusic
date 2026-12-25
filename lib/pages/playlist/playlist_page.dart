import 'package:mikazsukis_playlist/pages/catalog.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';
import 'package:mikazsukis_playlist/pages/playlist/provider.dart';
import 'package:mikazsukis_playlist/utils/time_utils.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';
import 'package:mikazsukis_playlist/widgets/song_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class PlaylistPage extends ConsumerStatefulWidget {
  final int id;

  const PlaylistPage(this.id, {super.key});

  @override
  ConsumerState<PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends ConsumerState<PlaylistPage> {
  final TextEditingController _filterController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _filter = '';
  bool _searching = false;

  @override
  void dispose() {
    _filterController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(playlistDetailProvider(widget.id));
    final playingMedia = ref.watch(mediaItemProvider).value;
    final appearance = ref.watch(appearanceProvider);
    final cs = Theme.of(context).colorScheme;
    final narrow = MediaQuery.sizeOf(context).width < 560;

    return detailAsync.when(
      loading: () => const Center(child: Md3eMorphingLoader()),
      error: (err, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('暂时无法加载歌单，请稍后重试', style: TextStyle(color: cs.error)),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: () =>
                  ref.invalidate(playlistDetailProvider(widget.id)),
              child: const Text('重试'),
            ),
          ],
        ),
      ),
      data: (data) {
        final pl = data.playlist;
        final allTracks = data.medias;
        final q = _filter.trim().toLowerCase();
        final tracks = q.isEmpty
            ? allTracks
            : allTracks
                  .where(
                    (s) =>
                        s.title.toLowerCase().contains(q) ||
                        (s.artist ?? '').toLowerCase().contains(q) ||
                        (s.album ?? '').toLowerCase().contains(q),
                  )
                  .toList();

        final playAll = Md3eSplitButton(
          expand: narrow,
          onPressed: allTracks.isEmpty
              ? null
              : () => MikazsukiMusicHandler().updateQueue(
                  allTracks,
                  index: 0,
                  queueName: 'playlist-${widget.id}',
                ),
          icon: const Icon(HugeIconsSolid.play, size: 17),
          label: '播放全部 (${allTracks.length})',
          trailingIcon: const Icon(Icons.shuffle_rounded, size: 17),
          trailingTooltip: '随机播放歌单',
          onTrailingPressed: allTracks.isEmpty
              ? null
              : () {
                  final shuffled = List.of(allTracks)..shuffle();
                  MikazsukiMusicHandler().updateQueue(
                    shuffled,
                    index: 0,
                    queueName: 'playlist-${widget.id}',
                  );
                },
        );
        return Stack(
          children: [
            CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Container(
                    margin: EdgeInsets.fromLTRB(
                      narrow ? 14 : 20,
                      narrow ? 60 : 64,
                      narrow ? 14 : 20,
                      12,
                    ),
                    padding: EdgeInsets.all(narrow ? 16 : 22),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [data.color.withAlpha(55), cs.surfaceContainerLow],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(
                        appearance.uiStyle.cardRadius,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Row(
                      crossAxisAlignment: narrow
                          ? CrossAxisAlignment.center
                          : CrossAxisAlignment.end,
                      children: [
                        CachedImage(
                          imageUrl: pl.picUrl,
                          width: narrow ? 92 : 148,
                          height: narrow ? 92 : 148,
                          borderRadius: (appearance.uiStyle.cardRadius - 4)
                              .clamp(10, 22),
                          pWidth: 400,
                          pHeight: 400,
                        ),
                        SizedBox(width: narrow ? 14 : 22),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                pl.name,
                                maxLines: narrow ? 3 : 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.headlineSmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      fontSize: narrow ? 18 : null,
                                    ),
                              ),
                              if (pl.creatorName.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '创建者：${pl.creatorName}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: cs.onSurfaceVariant,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                              if (!narrow && pl.description.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  pl.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: cs.onSurfaceVariant,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                              if (!narrow) ...[
                                const SizedBox(height: 12),
                                playAll,
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (narrow) ...[
                      if (pl.description.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          pl.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: cs.onSurfaceVariant,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      SizedBox(width: double.infinity, child: playAll),
                    ],
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                narrow ? 14 : 20,
                0,
                narrow ? 14 : 20,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              sliver: SliverList.separated(
                itemCount: tracks.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final song = tracks[index];
                  final isCurrent = playingMedia?.id == song.id;
                  void playThis() => MikazsukiMusicHandler().updateQueue(
                    tracks,
                    index: index,
                    queueName: 'playlist-${widget.id}',
                  );
                  return SongContextMenuRegion(
                    song: song,
                    onPlayNow: playThis,
                    child: Material(
                      color: isCurrent
                          ? cs.primaryContainer.withAlpha(140)
                          : cs.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(
                        appearance.uiStyle.itemRadius,
                      ),
                      child: ListTile(
                        contentPadding: narrow
                            ? const EdgeInsets.symmetric(horizontal: 8)
                            : null,
                        horizontalTitleGap: narrow ? 8 : null,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            appearance.uiStyle.itemRadius,
                          ),
                        ),
                        leading: SizedBox(
                          width: narrow ? 74 : 82,
                          child: Row(
                            children: [
                              SizedBox(
                                width: narrow ? 22 : 26,
                                child: isCurrent
                                    ? Icon(
                                        Icons.equalizer_rounded,
                                        size: 18,
                                        color: cs.primary,
                                      )
                                    : Text(
                                        '${index + 1}',
                                        maxLines: 1,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: cs.onSurfaceVariant,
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
                          maxLines: narrow ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: isCurrent ? cs.primary : null,
                          ),
                        ),
                        subtitle: SongCredits(song),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!narrow)
                              Text(
                                TimeUtils.formatDuration(
                                  (song.duration ?? Duration.zero).inSeconds,
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            SongMoreButton(song: song, onPlayNow: playThis),
                          ],
                        ),
                        onTap: playThis,
                      ),
                    ),
                  );
                },
              ),
            ),
              ],
            ),
            Positioned(
              top: narrow ? 10 : 14,
              left: narrow ? 16 : 22,
              right: narrow ? 16 : 22,
              child: Row(
                children: [
                  Md3eFloatingBackButton(
                    onPressed: () => context.pop(),
                  ),
                  const SizedBox(width: 12),
                  if (!narrow) ...[
                    const Spacer(),
                    SizedBox(
                      width: 248,
                      height: 42,
                      child: _buildGlassSearchPill(cs, autofocus: false),
                    ),
                  ] else if (_searching)
                    Expanded(
                      child: SizedBox(
                        height: 42,
                        child: _buildGlassSearchPill(
                          cs,
                          autofocus: true,
                          showCloseWhenEmpty: true,
                        ),
                      ),
                    )
                  else ...[
                    const Spacer(),
                    Md3eGlassIconButton(
                      icon: HugeIconsStroke.search01,
                      tooltip: '歌单内搜索',
                      size: 42,
                      iconSize: 19,
                      onPressed: () {
                        setState(() => _searching = true);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) _searchFocus.requestFocus();
                        });
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildGlassSearchPill(
    ColorScheme cs, {
    required bool autofocus,
    bool showCloseWhenEmpty = false,
  }) {
    return Md3eLiquidGlass(
      borderRadius: BorderRadius.circular(999),
      blurSigma: 20,
      opacity: 0.72,
      child: Material(
        color: Colors.transparent,
        child: TextField(
          controller: _filterController,
          focusNode: _searchFocus,
          autofocus: autofocus,
          onChanged: (v) => setState(() => _filter = v),
          style: TextStyle(fontSize: 13.5, color: cs.onSurface),
          decoration: InputDecoration(
            hintText: '歌单内搜索...',
            hintStyle: TextStyle(fontSize: 13.5, color: cs.onSurfaceVariant),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            isDense: true,
            prefixIcon: Icon(
              HugeIconsStroke.search01,
              size: 16,
              color: cs.onSurfaceVariant,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 11,
            ),
            suffixIcon: (_filter.isNotEmpty || showCloseWhenEmpty)
                ? IconButton(
                    iconSize: 16,
                    tooltip: _filter.isNotEmpty ? '清空' : '收起搜索',
                    onPressed: () {
                      _filterController.clear();
                      setState(() {
                        _filter = '';
                        if (showCloseWhenEmpty) _searching = false;
                      });
                    },
                    icon: const Icon(Icons.close_rounded),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}
