import 'dart:math' as math;

import 'package:mikazsukis_playlist/widgets/popular_artists.dart';
import 'package:mikazsukis_playlist/pages/catalog.dart';
import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/core/motion/motion.dart';
import 'package:mikazsukis_playlist/pages/home/provider.dart';
import 'package:mikazsukis_playlist/pages/playlist/provider.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';
import 'package:mikazsukis_playlist/router/app_router.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';
import 'package:mikazsukis_playlist/widgets/song_context_menu.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

String _formatPlayCount(int count) {
  if (count <= 0) return '';
  if (count >= 100000000) {
    return '${(count / 100000000).toStringAsFixed(1)}亿';
  }
  if (count >= 10000) {
    return '${(count / 10000).round()}万';
  }
  return '$count';
}

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  static String _lastDayKey = '';

  static String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = _todayKey();
    if (_lastDayKey.isNotEmpty && _lastDayKey != today) {
      _lastDayKey = today;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          ref.invalidate(newAlbumProvider);
        }
      });
    } else {
      _lastDayKey = today;
    }
    final homeAsync = ref.watch(newAlbumProvider);
    return homeAsync.when(
      data: (data) => _ExpressiveHomeContent(homeData: data),
      loading: () => const Center(child: Md3eMorphingLoader()),
      error: (err, _) => _ApiDisconnectedView(
        error: err.toString(),
        onRetry: () => ref.invalidate(newAlbumProvider),
      ),
    );
  }
}

class _ApiDisconnectedView extends StatelessWidget {
  final String error;
  final VoidCallback onRetry;

  const _ApiDisconnectedView({
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Icon(
                    Icons.cloud_off_rounded,
                    size: 32,
                    color: cs.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '加载音乐内容失败',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  '请检查网络连接后重试。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant, height: 1.5),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('重新加载'),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: () => context.go(AppRouter.setting),
                      icon: const Icon(Icons.settings_outlined, size: 18),
                      label: const Text('前往设置'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Smooth staggered entrance wrapper powered by [MotionSlideFadeEntrance].
class _FadeSlideIn extends StatelessWidget {
  final int delayMs;
  final Widget child;

  const _FadeSlideIn({
    this.delayMs = 0,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return MotionSlideFadeEntrance(
      delayMs: delayMs,
      child: child,
    );
  }
}

/// Horizontal carousel that cleanly consumes wheel events via PointerSignalResolver
/// so rolling the mouse wheel over this row NEVER triggers outer vertical scrolling at the same time.
class _HorizontalPlaylistCarousel extends StatefulWidget {
  final String title;
  final String subtitle;
  final String action;
  final VoidCallback? onRefresh;
  final bool refreshing;
  final List<PlaylistBrief> playlists;
  final UiStylePreset uiStyle;
  final bool showPlayCountBadge;
  final String? dailyCachePrefix;
  final ValueChanged<PlaylistBrief> onPlaylistTap;

  const _HorizontalPlaylistCarousel({
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onRefresh,
    required this.refreshing,
    required this.playlists,
    required this.uiStyle,
    required this.onPlaylistTap,
    this.showPlayCountBadge = false,
    this.dailyCachePrefix,
  });

  @override
  State<_HorizontalPlaylistCarousel> createState() =>
      _HorizontalPlaylistCarouselState();
}

class _HorizontalPlaylistCarouselState
    extends State<_HorizontalPlaylistCarousel> {
  final ScrollController _controller = ScrollController(keepScrollOffset: false);

  @override
  void didUpdateWidget(_HorizontalPlaylistCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playlists.firstOrNull?.id != widget.playlists.firstOrNull?.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _controller.hasClients) _controller.jumpTo(0);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDesktop = MediaQuery.sizeOf(context).width >= 760;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontSize: isDesktop ? null : 18,
                          ),
                    ),
                  ),
                  if (isDesktop) ...[
                    const SizedBox(width: 8),
                    Text(
                      widget.subtitle,
                      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5),
                    ),
                  ],
                ],
              ),
            ),
            TextButton.icon(
              onPressed: widget.onRefresh,
              icon: widget.refreshing
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 18),
              label: Text(widget.action),
            ),
            if (isDesktop) ...[
              const SizedBox(width: 8),
              Md3eGlassIconButton(
                size: 34,
                iconSize: 19,
                tooltip: '向左滑动',
                onPressed: () => _scrollBy(-520),
                icon: Icons.chevron_left_rounded,
              ),
              const SizedBox(width: 6),
              Md3eGlassIconButton(
                size: 34,
                iconSize: 19,
                tooltip: '向右滑动',
                onPressed: () => _scrollBy(520),
                icon: Icons.chevron_right_rounded,
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        if (widget.playlists.isEmpty)
          const Text('暂时没有歌单，点「换一批」再试试')
        else SizedBox(
          height: 256,
          child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent && _controller.hasClients) {
                final pos = _controller.position;
                final delta = event.scrollDelta.dx != 0
                    ? event.scrollDelta.dx
                    : event.scrollDelta.dy;
                final canScrollRight =
                    delta > 0 && pos.pixels < pos.maxScrollExtent - 0.5;
                final canScrollLeft = delta < 0 && pos.pixels > 0.5;

                // Register with PointerSignalResolver so ONLY this horizontal row
                // consumes the scroll event and the outer vertical page stays still!
                if (canScrollRight || canScrollLeft) {
                  GestureBinding.instance.pointerSignalResolver.register(
                    event,
                    (PointerSignalEvent resolved) {
                      if (!_controller.hasClients) return;
                      final p = _controller.position;
                      final target =
                          (p.pixels + delta * 1.4).clamp(0.0, p.maxScrollExtent);
                      _controller.animateTo(
                        target,
                        duration: const Duration(milliseconds: 140),
                        curve: Curves.easeOutCubic,
                      );
                    },
                  );
                }
              }
            },
            child: MediaQuery.removePadding(
              context: context,
              removeBottom: true,
              removeTop: true,
              child: Scrollbar(
                controller: _controller,
                thumbVisibility: isDesktop,
                child: ListView.separated(
                  controller: _controller,
                  padding: const EdgeInsets.fromLTRB(6, 10, 6, 22),
                  scrollDirection: Axis.horizontal,
                  itemCount: widget.playlists.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                  itemBuilder: (context, index) {
                    final pl = widget.playlists[index];
                    return PlaylistContextMenuRegion(
                      key: ValueKey(pl.id),
                      playlist: pl,
                      child: _PlaylistCard(
                        playlist: pl,
                        uiStyle: widget.uiStyle,
                        showPlayCount: widget.showPlayCountBadge,
                        cacheKey: widget.dailyCachePrefix != null
                            ? '${widget.dailyCachePrefix}_${pl.id}'
                            : null,
                        onTap: () => widget.onPlaylistTap(pl),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ExpressiveHomeContent extends ConsumerWidget {
  final HomeData homeData;

  const _ExpressiveHomeContent({required this.homeData});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    final playingMedia = ref.watch(mediaItemProvider).value;
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 860;
    final tracks = homeData.dailySongs.isNotEmpty
        ? homeData.dailySongs
        : homeData.newSongs;
    final compact = appearance.uiStyle == UiStylePreset.compact;
    final nickname = NeteaseApiService().currentUser?.nickname;
    final today = HomeData.todayKey();
    if (homeData.radarDayKey.isNotEmpty &&
        homeData.radarDayKey != today &&
        homeData.refreshing == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          ref.read(newAlbumProvider.notifier).refresh(HomeRefresh.radar);
        }
      });
    }

    Future<void> refresh(HomeRefresh part) async {
      if (part == HomeRefresh.all) ref.invalidate(popularArtistsProvider);
      final message = await ref.read(newAlbumProvider.notifier).refresh(part);
      if (!context.mounted) return;
      if (part != HomeRefresh.playlists) {
        for (final pl in homeData.radarPlaylists) {
          ref.invalidate(playlistDetailProvider(pl.id));
        }
      }
      if (message != null) {
        showMd3eGlassToast(context, message);
      }
    }

    return RefreshIndicator(
      onRefresh: () => refresh(HomeRefresh.all),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              width < 600 ? 12 : (compact ? 18 : 24),
              width < 600 ? 10 : (compact ? 16 : 20),
              width < 600 ? 12 : (compact ? 18 : 24),
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // MD3E Expressive Hero Card
                _FadeSlideIn(
                  delayMs: 0,
                  child: _DailyMixHeroCard(
                    coverUrl: homeData.heroCover,
                    tracks: tracks,
                    radius: appearance.uiStyle.cardRadius,
                    onPlayAll: () {
                      if (tracks.isNotEmpty) {
                        MikazsukiMusicHandler().updateQueue(
                          tracks,
                          index: 0,
                          queueName: 'daily-mix',
                        );
                      }
                    },
                    onPlayTrack: (index) {
                      if (index >= 0 && index < tracks.length) {
                        MikazsukiMusicHandler().updateQueue(
                          tracks,
                          index: index,
                          queueName: 'daily-mix',
                        );
                      }
                    },
                    onLoginTap: () => context.push(AppRouter.login),
                  ),
                ),

                // Account's Official Radar Playlists Section (私人雷达 / 日系雷达 / 宝藏雷达...)
                if (homeData.radarPlaylists.isNotEmpty) ...[
                  SizedBox(height: compact ? 20 : 28),
                  _FadeSlideIn(
                    delayMs: 70,
                    child: _HorizontalPlaylistCarousel(
                      title: nickname != null && nickname.isNotEmpty
                          ? '$nickname 的雷达歌单'
                          : '官方雷达歌单',
                      action: '刷新',
                      refreshing: homeData.refreshing == HomeRefresh.radar,
                      onRefresh: homeData.refreshing == null
                          ? () => refresh(HomeRefresh.radar)
                          : null,
                      subtitle: '${homeData.radarPlaylists.length} 个专属雷达',
                      playlists: homeData.radarPlaylists,
                      uiStyle: appearance.uiStyle,
                      showPlayCountBadge: true,
                      dailyCachePrefix:
                          'radar_${homeData.radarDayKey.isNotEmpty ? homeData.radarDayKey : today}_v${homeData.radarCoverRevision}',
                      onPlaylistTap: (pl) =>
                          context.push(AppRouter.playlist, extra: pl.id),
                    ),
                  ),
                ],

                if (appearance.showHotArtists) ...[
                  SizedBox(height: compact ? 14 : 20),
                  const PopularArtists(),
                ],

                // Recommended Playlists Section
                SizedBox(height: compact ? 18 : 26),
                _FadeSlideIn(
                  delayMs: 120,
                  child: _HorizontalPlaylistCarousel(
                    title: '推荐歌单',
                    action: '换一批',
                    refreshing: homeData.refreshing == HomeRefresh.playlists,
                    onRefresh: homeData.refreshing == null
                        ? () => refresh(HomeRefresh.playlists)
                        : null,
                    subtitle: '${homeData.playlists.length} 个精选歌单',
                    playlists: homeData.playlists,
                    uiStyle: appearance.uiStyle,
                    showPlayCountBadge: true,
                    onPlaylistTap: (pl) =>
                        context.push(AppRouter.playlist, extra: pl.id),
                  ),
                ),
                SizedBox(height: compact ? 18 : 26),

                // Daily / New Songs Section
                _FadeSlideIn(
                  delayMs: 170,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              NeteaseApiService().hasCookie
                                  ? '每日推荐歌曲'
                                  : '精选新歌速递',
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          const SizedBox(width: 6),
                          FilledButton.tonalIcon(
                            onPressed: () {
                              if (tracks.isNotEmpty) {
                                MikazsukiMusicHandler().updateQueue(
                                  tracks,
                                  index: 0,
                                  queueName: 'home-tracks',
                                );
                              }
                            },
                            icon: const Icon(Icons.play_arrow_rounded, size: 18),
                            label: const Text('播放全部'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: isWide ? 2 : 1,
                          mainAxisSpacing: compact ? 8 : 10,
                          crossAxisSpacing: compact ? 10 : 12,
                          mainAxisExtent: compact ? 66 : 74,
                        ),
                        itemCount: tracks.length.clamp(0, 20),
                        itemBuilder: (context, index) {
                          final song = tracks[index];
                          final isCurrent = playingMedia?.id == song.id;
                          void playThis() => MikazsukiMusicHandler().updateQueue(
                                tracks,
                                index: index,
                                queueName: 'home-tracks',
                              );
                          return SongContextMenuRegion(
                            song: song,
                            onPlayNow: playThis,
                            child: _TrackTile(
                              song: song,
                              isCurrent: isCurrent,
                              uiStyle: appearance.uiStyle,
                              onTap: playThis,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _DailyMixHeroCard extends ConsumerStatefulWidget {
  final String coverUrl;
  final List<MediaItem> tracks;
  final double radius;
  final VoidCallback onPlayAll;
  final ValueChanged<int> onPlayTrack;
  final VoidCallback onLoginTap;

  const _DailyMixHeroCard({
    required this.coverUrl,
    required this.tracks,
    required this.radius,
    required this.onPlayAll,
    required this.onPlayTrack,
    required this.onLoginTap,
  });

  @override
  ConsumerState<_DailyMixHeroCard> createState() => _DailyMixHeroCardState();
}

class _DailyMixHeroCardState extends ConsumerState<_DailyMixHeroCard> {
  final math.Random _random = math.Random();
  ({String line, MediaItem song, int index})? _quote;
  int _fetchEpoch = 0;

  @override
  void initState() {
    super.initState();
    _pickRandomQuote();
  }

  @override
  void didUpdateWidget(covariant _DailyMixHeroCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIds = oldWidget.tracks.map((t) => t.id).join(',');
    final newIds = widget.tracks.map((t) => t.id).join(',');
    if (oldIds != newIds) {
      _pickRandomQuote();
    }
  }

  Future<void> _pickRandomQuote() async {
    final epoch = ++_fetchEpoch;
    final tracks = widget.tracks;
    if (tracks.isEmpty) {
      if (mounted && _quote != null) setState(() => _quote = null);
      return;
    }

    final indices = List<int>.generate(tracks.length, (i) => i)
      ..shuffle(_random);
    final api = ref.read(homeApiProvider);
    final maxAttempts = math.min(indices.length, 4);

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      final idx = indices[attempt];
      final song = tracks[idx];
      try {
        final lyrics = await api.songLyric(song.id);
        if (!mounted || epoch != _fetchEpoch) return;
        final picked = pickRandomHeroLyricLine(lyrics, random: _random);
        if (picked != null && picked.isNotEmpty) {
          setState(() => _quote = (line: picked, song: song, index: idx));
          return;
        }
      } catch (_) {
        // Try another recommended song when lyric fetch fails.
      }
    }
    if (mounted && epoch == _fetchEpoch && _quote != null) {
      setState(() => _quote = null);
    }
  }

  Widget _buildSubtitle(BuildContext context, {required bool narrow}) {
    final cs = Theme.of(context).colorScheme;
    final motion = MotionTheme.of(context);
    final quote = _quote;
    final trackCount = widget.tracks.length;

    final String text = quote != null
        ? (narrow
              ? '「${quote.line}」 · ${quote.song.title}'
              : '「${quote.line}」  —— 《${quote.song.title}》')
        : (narrow ? '共 $trackCount 首今日精选' : '共 $trackCount 首今日精选曲目');

    final style = narrow
        ? TextStyle(
            fontSize: 12,
            height: 1.35,
            color: cs.onPrimaryContainer.withAlpha(215),
          )
        : TextStyle(
            fontSize: 13,
            height: 1.4,
            color: cs.onSurfaceVariant,
          );

    final label = Text(
      text,
      key: ValueKey(text),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: style,
    );

    final animated = AnimatedSwitcher(
      duration: motion.effectsFast,
      switchInCurve: MotionCurves.effects,
      switchOutCurve: MotionCurves.effectsFast,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.centerLeft,
        children: [...previousChildren, ?currentChild],
      ),
      child: label,
    );

    if (quote == null) return animated;
    return Tooltip(
      message: '点击播放《${quote.song.title}》',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onPlayTrack(quote.index),
          child: animated,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasLogin = NeteaseApiService().hasCookie;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final radius = widget.radius;
    final coverUrl = widget.coverUrl;

    Future<void> startFm() async {
      final ok = await MikazsukiMusicHandler().startPersonalFm();
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              hasLogin ? '私人 FM 暂时没有返回歌曲，请稍后重试' : '请先登录网易云账号以开启私人 FM',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }

    if (narrow) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: ShapeDecoration(
          gradient: LinearGradient(
            colors: [
              cs.primaryContainer,
              cs.secondaryContainer.withAlpha(220),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          shape: squircleShape(radius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CachedImage(
                  imageUrl: coverUrl,
                  width: 78,
                  height: 78,
                  borderRadius: (radius - 6).clamp(10, 20),
                  pWidth: 260,
                  pHeight: 260,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surface.withAlpha(185),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '每日精选',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '探索今日好音乐',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: cs.onPrimaryContainer,
                            ),
                      ),
                      const SizedBox(height: 3),
                      _buildSubtitle(context, narrow: true),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  flex: 4,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                    ),
                    onPressed: widget.onPlayAll,
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text(
                      '立即播放',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 3,
                  child: FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                    ),
                    onPressed: startFm,
                    icon: const Icon(Icons.radio_rounded, size: 15),
                    label: const Text(
                      'FM',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 3,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                    ),
                    onPressed: () => hasLogin
                        ? context.go(AppRouter.together)
                        : widget.onLoginTap(),
                    icon: Icon(
                      hasLogin
                          ? Icons.podcasts_rounded
                          : Icons.person_outline_rounded,
                      size: 16,
                    ),
                    label: Text(
                      hasLogin ? '一起听' : '登录',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Md3eSurfaceCard(
      showWaveAccent: true,
      padding: const EdgeInsets.all(22),
      child: Row(
        children: [
          CachedImage(
            imageUrl: coverUrl,
            width: 112,
            height: 112,
            borderRadius: (radius - 6).clamp(12, 22),
            pWidth: 300,
            pHeight: 300,
          ),
          const SizedBox(width: 22),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: cs.tertiaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: cs.tertiary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        "每日精选 · 月律",
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: cs.onTertiaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '探索今日好音乐',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                _buildSubtitle(context, narrow: false),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: widget.onPlayAll,
                      icon: const Icon(Icons.play_arrow_rounded, size: 19),
                      label: const Text('立即播放'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: startFm,
                      icon: const Icon(Icons.radio_rounded, size: 17),
                      label: const Text('私人 FM'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.go(AppRouter.together),
                      icon: const Icon(Icons.podcasts_rounded, size: 17),
                      label: const Text('一起听'),
                    ),
                    if (!hasLogin)
                      OutlinedButton.icon(
                        onPressed: widget.onLoginTap,
                        icon: const Icon(Icons.person_outline_rounded, size: 18),
                        label: const Text('登录网易云账号'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaylistCard extends StatefulWidget {
  final PlaylistBrief playlist;
  final UiStylePreset uiStyle;
  final bool showPlayCount;
  final String? cacheKey;
  final VoidCallback onTap;

  const _PlaylistCard({
    required this.playlist,
    required this.uiStyle,
    required this.onTap,
    this.showPlayCount = false,
    this.cacheKey,
  });

  @override
  State<_PlaylistCard> createState() => _PlaylistCardState();
}

class _PlaylistCardState extends State<_PlaylistCard> {
  bool _hovered = false;
  bool _loadingPlay = false;

  Future<void> _playPlaylistNow() async {
    if (_loadingPlay) return;
    setState(() => _loadingPlay = true);
    try {
      final id = widget.playlist.id;
      final detail = await NeteaseApiService().playlistDetail(id);
      if (detail.tracks.isNotEmpty) {
        await MikazsukiMusicHandler().updateQueue(
          detail.tracks,
          index: 0,
          queueName: 'playlist-$id',
        );
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('歌单内暂无可播放曲目'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('获取歌单歌曲失败，请稍后重试'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingPlay = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final motion = MotionTheme.of(context);
    final radius = widget.uiStyle.cardRadius;
    final innerRadius = (radius - 6).clamp(8.0, 20.0);
    final playCountText =
        widget.showPlayCount ? _formatPlayCount(widget.playlist.playCount) : '';

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: MotionPressScale(
        pressedScale: motion.isFluid ? 0.955 : 0.972,
        scene: MotionScene.cardExpand,
        child: MotionScale(
          scale: _hovered ? (motion.isFluid ? 1.032 : 1.018) : 1.0,
          scene: MotionScene.cardExpand,
          child: MotionContainer(
            scene: MotionScene.cardExpand,
            width: 166,
            decoration: BoxDecoration(
          color: _hovered
              ? cs.surfaceContainerHigh
              : (widget.uiStyle == UiStylePreset.outlined
                  ? cs.surface
                  : cs.surfaceContainerLow),
          borderRadius: BorderRadius.circular(
            _hovered ? (radius - 6).clamp(10.0, 22.0) : radius,
          ),
          border: Border.all(
            color: _hovered
                ? cs.primary.withAlpha(155)
                : (widget.uiStyle.showBorder
                    ? cs.outlineVariant.withAlpha(140)
                    : Colors.transparent),
          ),
          boxShadow: _hovered
              ? [
                  BoxShadow(
                    color: cs.primary.withAlpha(32),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ]
              : const [],
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      CachedImage(
                        imageUrl: widget.playlist.picUrl,
                        cacheKey: widget.cacheKey,
                        width: 146,
                        height: 146,
                        borderRadius: innerRadius,
                        pWidth: 360,
                        pHeight: 360,
                      ),
                      if (playCountText.isNotEmpty)
                        Positioned(
                          left: 8,
                          top: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withAlpha(135),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.headphones_rounded,
                                  size: 11,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  playCountText,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Builder(
                          builder: (context) {
                            final isTouch =
                                MediaQuery.sizeOf(context).width < 760;
                            final visible = _hovered || _loadingPlay || isTouch;
                            return AnimatedScale(
                              scale: visible ? 1.0 : 0.72,
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutBack,
                              child: AnimatedOpacity(
                                duration: const Duration(milliseconds: 160),
                                opacity: _hovered || _loadingPlay
                                    ? 1.0
                                    : (isTouch ? 0.92 : 0.0),
                                child: Tooltip(
                                  message: '直接播放歌单',
                                  child: Material(
                                    color: cs.primary,
                                    shape: const CircleBorder(),
                                    elevation: 4,
                                    shadowColor: Colors.black.withAlpha(100),
                                    child: InkWell(
                                      customBorder: const CircleBorder(),
                                      onTap: _playPlaylistNow,
                                      child: SizedBox(
                                        width: 36,
                                        height: 36,
                                        child: Center(
                                          child: _loadingPlay
                                              ? SizedBox(
                                                  width: 16,
                                                  height: 16,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                    color: cs.onPrimary,
                                                  ),
                                                )
                                              : Icon(
                                                  Icons.play_arrow_rounded,
                                                  size: 20,
                                                  color: cs.onPrimary,
                                                ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    widget.playlist.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ),
        ),
      ),
    );
  }
}

class _TrackTile extends StatefulWidget {
  final MediaItem song;
  final bool isCurrent;
  final UiStylePreset uiStyle;
  final VoidCallback onTap;

  const _TrackTile({
    required this.song,
    required this.isCurrent,
    required this.uiStyle,
    required this.onTap,
  });

  @override
  State<_TrackTile> createState() => _TrackTileState();
}

class _TrackTileState extends State<_TrackTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = widget.uiStyle.itemRadius;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: MotionPressScale(
        pressedScale: 0.985,
        scene: MotionScene.cardExpand,
        child: MotionContainer(
          scene: MotionScene.cardExpand,
          decoration: BoxDecoration(
          color: widget.isCurrent
              ? cs.primaryContainer.withAlpha(155)
              : (_hovered
                  ? cs.surfaceContainerHigh
                  : (widget.uiStyle == UiStylePreset.outlined
                      ? cs.surface
                      : cs.surfaceContainerLow)),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: widget.isCurrent
                ? cs.primary.withAlpha(140)
                : (_hovered
                    ? cs.primary.withAlpha(70)
                    : (widget.uiStyle.showBorder
                        ? cs.outlineVariant.withAlpha(130)
                        : Colors.transparent)),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  CachedImage(
                    imageUrl: widget.song.artUri?.toString() ?? '',
                    width: 50,
                    height: 50,
                    borderRadius: (radius - 4).clamp(6, 14),
                    pWidth: 160,
                    pHeight: 160,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color:
                                widget.isCurrent ? cs.primary : cs.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        SongCredits(widget.song,
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedScale(
                    scale: _hovered || widget.isCurrent ? 1.12 : 1.0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      widget.isCurrent
                          ? Icons.equalizer_rounded
                          : Icons.play_arrow_rounded,
                      size: 21,
                      color: widget.isCurrent || _hovered
                          ? cs.primary
                          : cs.onSurfaceVariant,
                    ),
                  ),
                  SongMoreButton(
                    song: widget.song,
                    onPlayNow: widget.onTap,
                    iconSize: 19,
                  ),
                ],
              ),
            ),
          ),
        ),
        ),
      ),
    );
  }
}
