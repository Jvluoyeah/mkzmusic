import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/pages/home/provider.dart';
import 'package:mikazsukis_playlist/pages/user/provider.dart';
import 'package:mikazsukis_playlist/router/app_router.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:mikazsukis_playlist/widgets/song_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class UserPage extends ConsumerWidget {
  const UserPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final libAsync = ref.watch(userLibraryProvider);

    return libAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('加载用户信息失败: $e', style: TextStyle(color: cs.error)),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: () => ref.invalidate(userLibraryProvider),
              child: const Text('重试'),
            ),
          ],
        ),
      ),
      data: (data) {
        final user = data.user;
        if (user == null) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 36,
                        backgroundColor: cs.primaryContainer,
                        child: Icon(
                          HugeIconsSolid.user,
                          size: 34,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '登录网易云音乐账号',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '同步你的收藏歌单、每日推荐与更高音质播放',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: () => context.push(AppRouter.login),
                        icon: const Icon(Icons.login_rounded, size: 18),
                        label: const Text('立即登录'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final width = MediaQuery.sizeOf(context).width;
        final narrow = width < 600;
        final crossCount = width >= 1000 ? 4 : (width >= 700 ? 3 : 2);

        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Container(
                margin: EdgeInsets.fromLTRB(
                  narrow ? 16 : 24,
                  narrow ? 12 : 20,
                  narrow ? 16 : 24,
                  narrow ? 14 : 20,
                ),
                padding: EdgeInsets.all(narrow ? 16 : 22),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withAlpha(130),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  children: [
                    CachedImage(
                      imageUrl: user.avatarUrl,
                      width: narrow ? 56 : 72,
                      height: narrow ? 56 : 72,
                      borderRadius: narrow ? 28 : 36,
                      pWidth: 200,
                      pHeight: 200,
                    ),
                    SizedBox(width: narrow ? 12 : 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.nickname,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  fontSize: narrow ? 19 : null,
                                ),
                          ),
                          if (user.signature.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              user.signature,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: narrow ? 12.5 : 14,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (narrow)
                      IconButton.outlined(
                        tooltip: '退出登录',
                        onPressed: () async {
                          await NeteaseApiService().clearSession();
                          ref.invalidate(userLibraryProvider);
                          ref.invalidate(newAlbumProvider);
                        },
                        icon: const Icon(Icons.logout_rounded, size: 18),
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: () async {
                          await NeteaseApiService().clearSession();
                          ref.invalidate(userLibraryProvider);
                          ref.invalidate(newAlbumProvider);
                        },
                        icon: const Icon(Icons.logout_rounded, size: 18),
                        label: const Text('退出登录'),
                      ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              sliver: SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Text(
                    '我的歌单 (${data.playlists.length})',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossCount,
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 14,
                  childAspectRatio: 0.82,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final pl = data.playlists[index];
                    return PlaylistContextMenuRegion(
                      playlist: pl,
                      child: Material(
                        color: cs.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(24),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () =>
                              context.push(AppRouter.playlist, extra: pl.id),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: CachedImage(
                                      imageUrl: pl.picUrl,
                                      borderRadius: 18,
                                      pWidth: 360,
                                      pHeight: 360,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  pl.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  '${pl.trackCount} 首歌曲',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                  childCount: data.playlists.length,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
