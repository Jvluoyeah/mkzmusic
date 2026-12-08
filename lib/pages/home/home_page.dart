import 'package:audio_service/audio_service.dart';
import 'package:bujuan_music/common/bujuan_music_handler.dart';
import 'package:bujuan_music/common/netease_api_service.dart';
import 'package:bujuan_music/common/theme_settings.dart';
import 'package:bujuan_music/pages/home/provider.dart';
import 'package:bujuan_music/pages/main/provider.dart';
import 'package:bujuan_music/router/app_router.dart';
import 'package:bujuan_music/widgets/cache_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final homeAsync = ref.watch(newAlbumProvider);
    return homeAsync.when(
      data: (data) => _ExpressiveHomeContent(homeData: data),
      loading: () => const Center(child: CircularProgressIndicator()),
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
                  '请检查网络连接后重试；若使用了外部接口服务，也可前往设置切换回内置直连模式。',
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
                      icon: const Icon(HugeIconsStroke.settings03, size: 18),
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

class _ExpressiveHomeContent extends ConsumerStatefulWidget {
  final HomeData homeData;

  const _ExpressiveHomeContent({required this.homeData});

  @override
  ConsumerState<_ExpressiveHomeContent> createState() =>
      _ExpressiveHomeContentState();
}

class _ExpressiveHomeContentState
    extends ConsumerState<_ExpressiveHomeContent> {
  final ScrollController _playlistScrollController = ScrollController();

  @override
  void dispose() {
    _playlistScrollController.dispose();
    super.dispose();
  }

  void _scrollPlaylists(double delta) {
    if (!_playlistScrollController.hasClients) return;
    final pos = _playlistScrollController.position;
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    _playlistScrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final appearance = ref.watch(appearanceProvider);
    final playingMedia = ref.watch(mediaItemProvider).value;
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 860;
    final homeData = widget.homeData;
    final tracks =
        homeData.dailySongs.isNotEmpty ? homeData.dailySongs : homeData.newSongs;
    final compact = appearance.uiStyle == UiStylePreset.compact;

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(newAlbumProvider),
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              compact ? 18 : 24,
              compact ? 16 : 20,
              compact ? 18 : 24,
              28,
            ),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // MD3E Expressive Hero Card
                _DailyMixHeroCard(
                  coverUrl: homeData.heroCover,
                  trackCount: tracks.length,
                  radius: appearance.uiStyle.cardRadius,
                  onPlayAll: () {
                    if (tracks.isNotEmpty) {
                      BujuanMusicHandler().updateQueue(
                        tracks,
                        index: 0,
                        queueName: 'daily-mix',
                      );
                    }
                  },
                  onLoginTap: () => context.push(AppRouter.login),
                ),
                SizedBox(height: compact ? 20 : 28),

                // Recommended Playlists Section with Desktop Scroll Arrows
                Row(
                  children: [
                    Text(
                      '推荐歌单',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${homeData.playlists.length} 个精选歌单',
                      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                    ),
                    const Spacer(),
                    IconButton.filledTonal(
                      visualDensity: VisualDensity.compact,
                      tooltip: '向左滑动',
                      onPressed: () => _scrollPlaylists(-520),
                      icon: const Icon(Icons.chevron_left_rounded, size: 20),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filledTonal(
                      visualDensity: VisualDensity.compact,
                      tooltip: '向右滑动',
                      onPressed: () => _scrollPlaylists(520),
                      icon: const Icon(Icons.chevron_right_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 234,
                  child: Listener(
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent &&
                          _playlistScrollController.hasClients) {
                        final delta = event.scrollDelta.dx != 0
                            ? event.scrollDelta.dx
                            : event.scrollDelta.dy;
                        final pos = _playlistScrollController.position;
                        final target = (pos.pixels + delta)
                            .clamp(0.0, pos.maxScrollExtent);
                        _playlistScrollController.jumpTo(target);
                      }
                    },
                    child: Scrollbar(
                      controller: _playlistScrollController,
                      thumbVisibility: width >= 760,
                      child: ListView.separated(
                        controller: _playlistScrollController,
                        padding: const EdgeInsets.only(bottom: 12),
                        scrollDirection: Axis.horizontal,
                        itemCount: homeData.playlists.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 14),
                        itemBuilder: (context, index) {
                          final pl = homeData.playlists[index];
                          return _PlaylistCard(
                            playlist: pl,
                            uiStyle: appearance.uiStyle,
                            onTap: () => context.push(
                              AppRouter.playlist,
                              extra: pl.id,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                SizedBox(height: compact ? 18 : 26),

                // Daily / New Songs Section
                Row(
                  children: [
                    Text(
                      NeteaseApiService().hasCookie ? '每日推荐歌曲' : '精选新歌速递',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const Spacer(),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        if (tracks.isNotEmpty) {
                          BujuanMusicHandler().updateQueue(
                            tracks,
                            index: 0,
                            queueName: 'home-tracks',
                          );
                        }
                      },
                      icon: const Icon(HugeIconsSolid.play, size: 16),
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
                    return _TrackTile(
                      song: song,
                      isCurrent: isCurrent,
                      uiStyle: appearance.uiStyle,
                      onTap: () => BujuanMusicHandler().updateQueue(
                        tracks,
                        index: index,
                        queueName: 'home-tracks',
                      ),
                    );
                  },
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _DailyMixHeroCard extends StatelessWidget {
  final String coverUrl;
  final int trackCount;
  final double radius;
  final VoidCallback onPlayAll;
  final VoidCallback onLoginTap;

  const _DailyMixHeroCard({
    required this.coverUrl,
    required this.trackCount,
    required this.radius,
    required this.onPlayAll,
    required this.onLoginTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasLogin = NeteaseApiService().hasCookie;
    final narrow = MediaQuery.sizeOf(context).width < 520;

    return Container(
      padding: EdgeInsets.all(narrow ? 16 : 22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            cs.primaryContainer,
            cs.secondaryContainer.withAlpha(220),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Row(
        children: [
          CachedImage(
            imageUrl: coverUrl,
            width: narrow ? 84 : 112,
            height: narrow ? 84 : 112,
            borderRadius: (radius - 6).clamp(10, 22),
            pWidth: 300,
            pHeight: 300,
          ),
          SizedBox(width: narrow ? 14 : 22),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: cs.surface.withAlpha(185),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    "每日精选 · Mikazsuki's Playlist",
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '探索今日好音乐',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontSize: narrow ? 19 : null,
                        color: cs.onPrimaryContainer,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  '共 $trackCount 首推荐曲目 · 支持多音质切换与双语歌词',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: cs.onPrimaryContainer.withAlpha(205),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: onPlayAll,
                      icon: const Icon(HugeIconsSolid.play, size: 17),
                      label: const Text('立即播放'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final fm = await NeteaseApiService().personalFm();
                        if (fm.isNotEmpty) {
                          await BujuanMusicHandler().updateQueue(
                            fm,
                            index: 0,
                            queueName: 'personal-fm',
                          );
                        } else if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('请先登录网易云账号以开启私人 FM'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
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
                        onPressed: onLoginTap,
                        icon: const Icon(HugeIconsStroke.user, size: 17),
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
  final VoidCallback onTap;

  const _PlaylistCard({
    required this.playlist,
    required this.uiStyle,
    required this.onTap,
  });

  @override
  State<_PlaylistCard> createState() => _PlaylistCardState();
}

class _PlaylistCardState extends State<_PlaylistCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = widget.uiStyle.cardRadius;
    final innerRadius = (radius - 6).clamp(8.0, 20.0);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered ? 1.025 : 1.0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 166,
        decoration: BoxDecoration(
          color: _hovered
              ? cs.surfaceContainerHigh
              : (widget.uiStyle == UiStylePreset.outlined
                  ? cs.surface
                  : cs.surfaceContainerLow),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: _hovered
                ? cs.primary.withAlpha(140)
                : (widget.uiStyle.showBorder
                    ? cs.outlineVariant.withAlpha(140)
                    : Colors.transparent),
          ),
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
                        width: 146,
                        height: 146,
                        borderRadius: innerRadius,
                        pWidth: 360,
                        pHeight: 360,
                      ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 160),
                          opacity: _hovered ? 1 : 0,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: cs.primary,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withAlpha(65),
                                  blurRadius: 10,
                                ),
                              ],
                            ),
                            child: Icon(
                              HugeIconsSolid.play,
                              size: 16,
                              color: cs.onPrimary,
                            ),
                          ),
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
    );
  }
}

class _TrackTile extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = uiStyle.itemRadius;
    return Material(
      color: isCurrent
          ? cs.primaryContainer.withAlpha(155)
          : (uiStyle == UiStylePreset.outlined
              ? cs.surface
              : cs.surfaceContainerLow),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: uiStyle.showBorder || isCurrent
            ? BorderSide(
                color: isCurrent
                    ? cs.primary.withAlpha(120)
                    : cs.outlineVariant.withAlpha(130),
              )
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              CachedImage(
                imageUrl: song.artUri?.toString() ?? '',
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
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: isCurrent ? cs.primary : cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      song.artist ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                isCurrent ? Icons.equalizer_rounded : HugeIconsSolid.play,
                size: 19,
                color: isCurrent ? cs.primary : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}
