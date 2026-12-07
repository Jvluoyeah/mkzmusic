import 'package:audio_service/audio_service.dart';
import 'package:bujuan_music/common/bujuan_music_handler.dart';
import 'package:bujuan_music/common/netease_api_service.dart';
import 'package:bujuan_music/pages/home/provider.dart';
import 'package:bujuan_music/pages/main/provider.dart';
import 'package:bujuan_music/router/app_router.dart';
import 'package:bujuan_music/widgets/cache_image.dart';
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
          color: cs.surfaceContainerLow,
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
                  '尚未连接到 api-enhanced 服务',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  '当前地址：${NeteaseApiService().baseUrl}\n'
                  '请启动 NeteaseCloudMusicApiEnhanced/api-enhanced（如 npx @neteasecloudmusicapienhanced/api）或在设置中填写你的服务地址。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant, height: 1.5),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () => context.go(AppRouter.setting),
                      icon: const Icon(HugeIconsStroke.settings03, size: 18),
                      label: const Text('配置 API 地址'),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('重试连接'),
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

class _ExpressiveHomeContent extends ConsumerWidget {
  final HomeData homeData;

  const _ExpressiveHomeContent({required this.homeData});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final playingMedia = ref.watch(mediaItemProvider).value;
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 860;
    final tracks =
        homeData.dailySongs.isNotEmpty ? homeData.dailySongs : homeData.newSongs;

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(newAlbumProvider),
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // MD3E Expressive Hero Card
                _DailyMixHeroCard(
                  coverUrl: homeData.heroCover,
                  trackCount: tracks.length,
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
                const SizedBox(height: 28),

                // Recommended Playlists Section
                Row(
                  children: [
                    Text(
                      '推荐歌单',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const Spacer(),
                    Text(
                      '${homeData.playlists.length} 个精选歌单',
                      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 222,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: homeData.playlists.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (context, index) {
                      final pl = homeData.playlists[index];
                      return _PlaylistCard(
                        playlist: pl,
                        onTap: () =>
                            context.push(AppRouter.playlist, extra: pl.id),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 28),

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
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 12,
                    mainAxisExtent: 74,
                  ),
                  itemCount: tracks.length.clamp(0, 20),
                  itemBuilder: (context, index) {
                    final song = tracks[index];
                    final isCurrent = playingMedia?.id == song.id;
                    return _TrackTile(
                      song: song,
                      isCurrent: isCurrent,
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
  final VoidCallback onPlayAll;
  final VoidCallback onLoginTap;

  const _DailyMixHeroCard({
    required this.coverUrl,
    required this.trackCount,
    required this.onPlayAll,
    required this.onLoginTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasLogin = NeteaseApiService().hasCookie;

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            cs.primaryContainer,
            cs.secondaryContainer.withAlpha(220),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        children: [
          CachedImage(
            imageUrl: coverUrl,
            width: 112,
            height: 112,
            borderRadius: 22,
            pWidth: 300,
            pHeight: 300,
          ),
          const SizedBox(width: 22),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: cs.surface.withAlpha(180),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'api-enhanced · 每日精选',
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
                        color: cs.onPrimaryContainer,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  '共 $trackCount 首推荐曲目 · 点击即可通过 MediaKit 无损流畅播放',
                  style: TextStyle(
                    fontSize: 13,
                    color: cs.onPrimaryContainer.withAlpha(200),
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

class _PlaylistCard extends StatelessWidget {
  final PlaylistBrief playlist;
  final VoidCallback onTap;

  const _PlaylistCard({
    required this.playlist,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: 164,
      child: Material(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CachedImage(
                  imageUrl: playlist.picUrl,
                  width: 144,
                  height: 144,
                  borderRadius: 18,
                  pWidth: 360,
                  pHeight: 360,
                ),
                const SizedBox(height: 10),
                Text(
                  playlist.name,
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
    );
  }
}

class _TrackTile extends StatelessWidget {
  final MediaItem song;
  final bool isCurrent;
  final VoidCallback onTap;

  const _TrackTile({
    required this.song,
    required this.isCurrent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: isCurrent
          ? cs.primaryContainer.withAlpha(150)
          : cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              CachedImage(
                imageUrl: song.artUri?.toString() ?? '',
                width: 52,
                height: 52,
                borderRadius: 14,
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
                    const SizedBox(height: 3),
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
                isCurrent ? HugeIconsSolid.musicNote01 : HugeIconsSolid.play,
                size: 18,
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
