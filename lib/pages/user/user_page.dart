import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../common/download_manager_service.dart';
import '../../common/netease_api_service.dart';
import '../../common/listen_together_service.dart';
import '../../router/app_router.dart';
import '../../widgets/cache_image.dart';
import '../../widgets/player_sheets.dart';
import '../../widgets/sleep_timer.dart';
import '../../widgets/song_context_menu.dart';
import '../home/provider.dart';
import '../local_music.dart';
import 'cloud_drive_page.dart';
import 'download_manager_page.dart';
import 'provider.dart';

enum _Order {
  original('默认顺序'),
  name('歌单名称'),
  count('歌曲最多');

  const _Order(this.label);
  final String label;
}

class UserPage extends ConsumerStatefulWidget {
  const UserPage({super.key});
  @override
  ConsumerState<UserPage> createState() => _UserPageState();
}

class _UserPageState extends ConsumerState<UserPage> {
  final filter = TextEditingController();
  bool grid = true;
  _Order order = _Order.original;
  late final Future<SharedPreferences> _prefs;
  @override
  void initState() {
    super.initState();
    _prefs = SharedPreferences.getInstance();
    _prefs.then((prefs) {
      if (!mounted) return;
      setState(() {
        grid = prefs.getBool('library.grid') ?? true;
        order = _Order.values.firstWhere(
          (o) => o.name == prefs.getString('library.order'),
          orElse: () => _Order.original,
        );
      });
    });
  }

  @override
  void dispose() {
    filter.dispose();
    super.dispose();
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出登录？'),
        content: const Text('重新登录后可以继续访问云端歌单。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('退出登录'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    ref.invalidate(listenTogetherProvider);
    await NeteaseApiService().clearSession();
    if (!mounted) return;
    filter.clear();
    ref.invalidate(likedSongsProvider);
    ref.invalidate(userLibraryProvider);
    ref.invalidate(newAlbumProvider);
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(userLibraryProvider);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final user = data.value?.user;
    final query = filter.text.trim().toLowerCase();
    final playlists = (data.value?.playlists ?? const <PlaylistBrief>[])
        .where(
          (p) =>
              p.name.toLowerCase().contains(query) ||
              p.creatorName.toLowerCase().contains(query),
        )
        .toList();
    if (order == _Order.name) {
      playlists.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    } else if (order == _Order.count) {
      playlists.sort((a, b) => b.trackCount.compareTo(a.trackCount));
    }

    return LayoutBuilder(
      builder: (context, box) {
        final pad = box.maxWidth < 600 ? 12.0 : 24.0;
        final columns = (box.maxWidth / 180).floor().clamp(2, 7);
        final width = (box.maxWidth - 2 * pad - (columns - 1) * 14) / columns;
        return RefreshIndicator(
          onRefresh: () async {
            try {
              ref.invalidate(userLibraryProvider);
              await ref.read(userLibraryProvider.future);
            } catch (_) {
              /* The inline retry handles this. */
            }
          },
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(pad, 16, pad, 8),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '音乐库',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (user != null) ...[
                            if (user.avatarUrl.isEmpty)
                              const CircleAvatar(
                                radius: 15,
                                child: Icon(Icons.person_outline_rounded, size: 18),
                              )
                            else
                              CachedImage(
                                imageUrl: user.avatarUrl,
                                width: 30,
                                height: 30,
                                borderRadius: 15,
                                pWidth: 100,
                                pHeight: 100,
                              ),
                            const SizedBox(width: 8),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: box.maxWidth * .36,
                              ),
                              child: Text(
                                user.nickname,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            IconButton(
                              tooltip: '退出登录',
                              onPressed: _signOut,
                              icon: const Icon(Icons.logout_rounded, size: 20),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 16),
                      ValueListenableBuilder(
                        valueListenable: sleepTimer,
                        builder: (context, end, _) => ListenableBuilder(
                          listenable: DownloadManagerService(),
                          builder: (context, _) {
                            final downloadingCount =
                                DownloadManagerService().runningCount;
                            final localTile = _Shortcut(
                              '本地音乐',
                              Icons.folder_copy_outlined,
                              cs.primaryContainer,
                              cs.onPrimaryContainer,
                              () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const LocalMusic(),
                                ),
                              ),
                            );
                            final downloadTile = _Shortcut(
                              downloadingCount > 0
                                  ? '下载中 · $downloadingCount'
                                  : '下载管理',
                              downloadingCount > 0
                                  ? Icons.downloading_rounded
                                  : Icons.download_for_offline_outlined,
                              cs.secondaryContainer,
                              cs.onSecondaryContainer,
                              () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => DownloadManagerPage(
                                    initialTab: downloadingCount > 0 ? 1 : 0,
                                  ),
                                ),
                              ),
                            );
                            final cloudTile = _Shortcut(
                              '音乐云盘',
                              Icons.cloud_outlined,
                              cs.surfaceContainerHigh,
                              cs.onSurface,
                              () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const CloudDrivePage(),
                                ),
                              ),
                            );
                            final queueTile = _Shortcut(
                              '播放队列',
                              Icons.queue_music_rounded,
                              cs.surfaceContainerHighest,
                              cs.onSurface,
                              () => showPlayQueueSheet(context),
                            );
                            final sleepTile = _Shortcut(
                              end == null
                                  ? '睡眠定时'
                                  : TimeOfDay.fromDateTime(end).format(context),
                              Icons.bedtime_outlined,
                              cs.tertiaryContainer,
                              cs.onTertiaryContainer,
                              () => showSleepTimer(context),
                            );

                            if (box.maxWidth >= 560) {
                              return Row(
                                children: [
                                  localTile,
                                  const SizedBox(width: 8),
                                  downloadTile,
                                  const SizedBox(width: 8),
                                  cloudTile,
                                  const SizedBox(width: 8),
                                  queueTile,
                                  const SizedBox(width: 8),
                                  sleepTile,
                                ],
                              );
                            }
                            return Column(
                              children: [
                                Row(
                                  children: [
                                    localTile,
                                    const SizedBox(width: 8),
                                    downloadTile,
                                    const SizedBox(width: 8),
                                    cloudTile,
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    queueTile,
                                    const SizedBox(width: 8),
                                    sleepTile,
                                  ],
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (data.isLoading)
                        const LinearProgressIndicator()
                      else if (data.hasError)
                        Center(
                          child: TextButton.icon(
                            onPressed: () =>
                                ref.invalidate(userLibraryProvider),
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('云端歌单加载失败，点击重试'),
                          ),
                        )
                      else if (user == null)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(
                            child: Icon(Icons.person_outline_rounded),
                          ),
                          title: const Text('登录网易云音乐'),
                          subtitle: const Text('同步创建和收藏的歌单'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => context.push(AppRouter.login),
                        )
                      else ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '我的歌单 · ${playlists.length}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            PopupMenuButton<_Order>(
                              tooltip: '歌单排序',
                              initialValue: order,
                              icon: const Icon(Icons.sort_rounded),
                              onSelected: (value) async {
                                setState(() => order = value);
                                (await _prefs).setString(
                                  'library.order',
                                  value.name,
                                );
                              },
                              itemBuilder: (_) => [
                                for (final item in _Order.values)
                                  CheckedPopupMenuItem(
                                    value: item,
                                    checked: item == order,
                                    child: Text(item.label),
                                  ),
                              ],
                            ),
                            IconButton(
                              tooltip: grid ? '切换为列表' : '切换为网格',
                              icon: Icon(
                                grid
                                    ? Icons.view_list_rounded
                                    : Icons.grid_view_rounded,
                              ),
                              onPressed: () async {
                                setState(() => grid = !grid);
                                (await _prefs).setBool('library.grid', grid);
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: filter,
                          onChanged: (_) => setState(() {}),
                          onTapOutside: (_) => FocusScope.of(context).unfocus(),
                          decoration: InputDecoration(
                            hintText: '搜索歌单或创建者',
                            isDense: true,
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: filter.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: '清除筛选',
                                    onPressed: () => setState(filter.clear),
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (playlists.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(18),
                            child: Center(
                              child: Text(
                                query.isEmpty ? '暂时没有歌单' : '没有找到匹配的歌单',
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  pad,
                  0,
                  pad,
                  28 + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: grid
                    ? SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisExtent:
                              width +
                              12 +
                              MediaQuery.textScalerOf(context).scale(48),
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 14,
                        ),
                        itemCount: playlists.length,
                        itemBuilder: (_, i) => _playlist(playlists[i]),
                      )
                    : SliverList.builder(
                        itemCount: playlists.length,
                        itemBuilder: (_, i) => _playlist(playlists[i]),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _playlist(PlaylistBrief pl) {
    void open() => context.push(AppRouter.playlist, extra: pl.id);
    final fallback = _RecordCover(id: pl.id, grid: grid);
    final image = pl.picUrl.isEmpty
        ? fallback
        : CachedImage(
            errorWidget: fallback,
            imageUrl: pl.picUrl,
            width: grid ? double.infinity : 52,
            height: grid ? null : 52,
            borderRadius: grid ? 18 : 12,
            pWidth: grid ? 400 : 128,
            pHeight: grid ? 400 : 128,
          );
    final title = Text(
      pl.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
    );
    final subtitle = Text(
      [
        '${pl.trackCount} 首',
        if (pl.creatorName.isNotEmpty) pl.creatorName,
      ].join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall,
    );
    return PlaylistContextMenuRegion(
      playlist: pl,
      child: grid
          ? InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: open,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: SizedBox.expand(child: image)),
                  const SizedBox(height: 8),
                  title,
                  subtitle,
                ],
              ),
            )
          : ListTile(
              contentPadding: EdgeInsets.zero,
              leading: image,
              title: title,
              subtitle: subtitle,
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: open,
            ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color, foreground;
  final VoidCallback onTap;
  const _Shortcut(
    this.label,
    this.icon,
    this.color,
    this.foreground,
    this.onTap,
  );
  @override
  Widget build(BuildContext context) => Expanded(
    child: Material(
      color: color,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
          child: Column(
            children: [
              Icon(icon, color: foreground, size: 26),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: foreground,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// A local fallback when a playlist has no artwork or the CDN is unavailable.
class _RecordCover extends StatelessWidget {
  const _RecordCover({required this.id, required this.grid});
  final int id;
  final bool grid;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hue = (HSLColor.fromColor(colors.primary).hue + id * 137.508) % 360;
    final accent = HSLColor.fromAHSL(1, hue, 0.65, 0.6).toColor();
    return Container(
      width: grid ? double.infinity : 52,
      height: grid ? null : 52,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(grid ? 18 : 12),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(accent, Colors.white, .5)!, accent],
        ),
      ),
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox.square(
          dimension: 160,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 26,
                top: 18,
                child: Container(
                  width: 162,
                  height: 162,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: SweepGradient(
                      colors: [
                        Color(0xff15161b),
                        Color(0xff4d5159),
                        Color(0xff15161b),
                        Color(0xff121319),
                        Color(0xff3f414a),
                        Color(0xff15161b),
                      ],
                    ),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      for (double size = 68; size < 160; size += 6)
                        Container(
                          width: size,
                          height: size,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white12,
                              width: .6,
                            ),
                          ),
                        ),
                      CircleAvatar(
                        radius: 29,
                        backgroundColor: accent,
                        child: const CircleAvatar(
                          radius: 5,
                          backgroundColor: Colors.black87,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
