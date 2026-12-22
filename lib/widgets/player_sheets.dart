import 'dart:io';
import 'package:mikazsukis_playlist/pages/catalog.dart';
import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/desktop_lyrics_service.dart';
import 'package:mikazsukis_playlist/common/lyric_look.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/widgets/color_picker.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:mikazsukis_playlist/widgets/song_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class AudioQualityOption {
  final String key;
  final String shortLabel;
  final String title;
  final String subtitle;

  const AudioQualityOption({
    required this.key,
    required this.shortLabel,
    required this.title,
    required this.subtitle,
  });
}

const List<AudioQualityOption> kAudioQualityOptions = [
  AudioQualityOption(
    key: 'standard',
    shortLabel: '标准',
    title: '标准音质 (128k)',
    subtitle: '流畅省流量，所有歌曲可用',
  ),
  AudioQualityOption(
    key: 'higher',
    shortLabel: '较高',
    title: '较高音质 (192k)',
    subtitle: '均衡清晰，适合日常听歌',
  ),
  AudioQualityOption(
    key: 'exhigh',
    shortLabel: '极高',
    title: '极高音质 (320k)',
    subtitle: '高码率 MP3，细节丰富',
  ),
  AudioQualityOption(
    key: 'lossless',
    shortLabel: '无损',
    title: '无损音质 (FLAC)',
    subtitle: 'SQ 级 CD 无损音质（需会员/对应音源）',
  ),
  AudioQualityOption(
    key: 'hires',
    shortLabel: 'Hi-Res',
    title: 'Hi-Res 高解析度',
    subtitle: '超高解析度母带级音质（需会员）',
  ),
  AudioQualityOption(
    key: 'jyeffect',
    shortLabel: '环绕',
    title: '高清环绕声',
    subtitle: '空间环绕听感增强（需会员）',
  ),
  AudioQualityOption(
    key: 'jymaster',
    shortLabel: '母带',
    title: '超清母带',
    subtitle: '旗舰母带还原（需黑胶 SVIP）',
  ),
];

String audioQualityShortLabel(String key) {
  return kAudioQualityOptions
      .firstWhere((e) => e.key == key, orElse: () => kAudioQualityOptions[2])
      .shortLabel;
}

Future<void> showPlayQueueSheet(BuildContext context) async {
  final handler = MikazsukiMusicHandler();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return DraggableScrollableSheet(
        expand: false,
        snap: true,
        snapSizes: const [0.65],
        initialChildSize: 0.65,
        minChildSize: 0.38,
        maxChildSize: 0.9,
        builder: (context, scrollController) {
          return StreamBuilder<List<MediaItem>>(
            stream: handler.queue,
            initialData: handler.queue.value,
            builder: (context, queueSnap) {
              final items = queueSnap.data ?? const [];
              return StreamBuilder<MediaItem?>(
                stream: handler.mediaItem,
                initialData: handler.mediaItem.value,
                builder: (context, curSnap) {
                  final current = curSnap.data;
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 0, 14, 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '播放队列 · ${items.length}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(ctx).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ),
                            if (handler.canRollDice)
                              IconButton(
                                tooltip: handler.diceEnabled
                                    ? '再掷一次'
                                    : '骰子模式 · 打乱后顺序播放',
                                icon: const Icon(Icons.casino_rounded),
                                color: handler.diceEnabled ? cs.primary : null,
                                onPressed: () {
                                  handler.rollDice();
                                  if (!scrollController.hasClients) return;
                                  scrollController.animateTo(
                                    0,
                                    duration: const Duration(milliseconds: 260),
                                    curve: Curves.easeOut,
                                  );
                                },
                              ),
                            if (items.isNotEmpty) ...[
                              IconButton(
                                tooltip: '定位正在播放的歌曲',
                                icon: const Icon(Icons.my_location_rounded),
                                onPressed: () {
                                  if (!scrollController.hasClients) return;
                                  final pos = scrollController.position;
                                  final target =
                                      handler.currentIndex * 80.0 +
                                      48 -
                                      pos.viewportDimension / 2;
                                  scrollController.animateTo(
                                    target.clamp(0.0, pos.maxScrollExtent),
                                    duration: const Duration(milliseconds: 260),
                                    curve: Curves.easeOut,
                                  );
                                },
                              ),
                              IconButton(
                                tooltip: '清空队列',
                                icon: const Icon(Icons.delete_outline_rounded),
                                onPressed: () async {
                                  final clear = await showDialog<bool>(
                                    context: ctx,
                                    builder: (dialog) => AlertDialog(
                                      title: const Text('清空播放队列？'),
                                      content: Text(
                                        '将停止播放并移除队列中的 ${items.length} 首歌曲。',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(dialog),
                                          child: const Text('取消'),
                                        ),
                                        FilledButton(
                                          onPressed: () =>
                                              Navigator.pop(dialog, true),
                                          child: const Text('清空'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (clear != true || !ctx.mounted) return;
                                  await handler.clearQueue();
                                  if (ctx.mounted) Navigator.of(ctx).pop();
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: items.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      HugeIconsStroke.musicNote01,
                                      size: 42,
                                      color: cs.onSurfaceVariant.withAlpha(120),
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      '播放列表为空，去发现页挑一首歌吧',
                                      style: TextStyle(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : ReorderableListView.builder(
                                itemExtent: 80,
                                scrollController: scrollController,
                                buildDefaultDragHandles: false,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                itemCount: items.length,
                                onReorder: (oldIndex, newIndex) {
                                  handler.reorderQueue(oldIndex, newIndex);
                                },
                                proxyDecorator: (child, index, animation) {
                                  return AnimatedBuilder(
                                    animation: animation,
                                    builder: (context, _) {
                                      final t = Curves.easeOutCubic.transform(
                                        animation.value,
                                      );
                                      final scale = 1.0 + 0.025 * t;
                                      return Transform.scale(
                                        scale: scale,
                                        child: Material(
                                          elevation: 10 * t,
                                          shadowColor: cs.shadow.withAlpha(80),
                                          borderRadius: BorderRadius.circular(
                                            18,
                                          ),
                                          color: cs.surfaceContainerHighest,
                                          child: child,
                                        ),
                                      );
                                    },
                                  );
                                },
                                itemBuilder: (context, index) {
                                  final item = items[index];
                                  final isCurrent =
                                      current?.id == item.id &&
                                      handler.currentIndex == index;
                                  return Padding(
                                    key: ValueKey('${item.id}_$index'),
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: SongContextMenuRegion(
                                      song: item,
                                      onPlayNow: () => handler.playAt(index),
                                      child: AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 220,
                                        ),
                                        curve: Curves.easeOutCubic,
                                        decoration: BoxDecoration(
                                          color: isCurrent
                                              ? cs.primaryContainer.withAlpha(
                                                  155,
                                                )
                                              : Colors.transparent,
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                        ),
                                        child: ListTile(
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 6,
                                              ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                          ),
                                          leading: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              ReorderableDragStartListener(
                                                index: index,
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        right: 8,
                                                      ),
                                                  child: Icon(
                                                    Icons
                                                        .drag_indicator_rounded,
                                                    size: 20,
                                                    color: cs.onSurfaceVariant
                                                        .withAlpha(170),
                                                  ),
                                                ),
                                              ),
                                              CachedImage(
                                                imageUrl:
                                                    item.artUri?.toString() ??
                                                    '',
                                                width: 42,
                                                height: 42,
                                                borderRadius: 10,
                                                pWidth: 120,
                                                pHeight: 120,
                                              ),
                                            ],
                                          ),
                                          title: Text(
                                            item.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontWeight: isCurrent
                                                  ? FontWeight.w800
                                                  : FontWeight.w600,
                                              color: isCurrent
                                                  ? cs.primary
                                                  : cs.onSurface,
                                            ),
                                          ),
                                          subtitle: SongCredits(
                                            item,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                          trailing: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (isCurrent)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        right: 4,
                                                      ),
                                                  child: Icon(
                                                    Icons.equalizer_rounded,
                                                    color: cs.primary,
                                                    size: 20,
                                                  ),
                                                ),
                                              IconButton(
                                                tooltip: '移出播放列表',
                                                onPressed: () => handler
                                                    .removeFromQueue(index),
                                                icon: Icon(
                                                  Icons.close_rounded,
                                                  size: 18,
                                                  color: cs.onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                          onTap: () => handler.playAt(index),
                                        ),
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
            },
          );
        },
      );
    },
  );
}

Future<void> showAudioQualitySheet(BuildContext context) async {
  final api = NeteaseApiService();
  final handler = MikazsukiMusicHandler();
  final cellular = await api.onCellular();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      final selectedLevel = api.playbackLevel(cellular);
      final currentInfo = handler.currentPlayInfo;

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      cellular ? '移动流量音质' : '播放音质',
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Spacer(),
                    if (currentInfo != null && currentInfo.url.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '当前: ${currentInfo.qualityBadge}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: cs.onPrimaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '切换后会保持当前播放进度并立即重新加载音源；无权限时自动回退标准音质。',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                ...kAudioQualityOptions.map((opt) {
                  final active = selectedLevel == opt.key;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: active
                          ? cs.primaryContainer.withAlpha(150)
                          : cs.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(18),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        title: Text(
                          opt.title,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: active ? cs.primary : cs.onSurface,
                          ),
                        ),
                        subtitle: Text(
                          opt.subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        trailing: active
                            ? Icon(
                                Icons.check_circle_rounded,
                                color: cs.primary,
                              )
                            : null,
                        onTap: () async {
                          Navigator.of(ctx).pop();
                          await handler.changeAudioLevel(opt.key, cellular: cellular);
                        },
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      );
    },
  );
}

Future<void> showDesktopLyricsSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => Consumer(
      builder: (ctx, ref, _) {
        final cs = Theme.of(ctx).colorScheme;
        final appearance = ref.watch(appearanceProvider);
        final notifier = ref.read(appearanceProvider.notifier);
        final menuLyrics = Platform.isMacOS &&
            appearance.desktopLyricsMode == DesktopLyricsMode.taskbar;
        final supported = DesktopLyricsService().isSupported;

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '桌面歌词',
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Spacer(),
                    Switch(
                      value: supported && appearance.desktopLyricsEnabled,
                      onChanged: supported
                          ? (v) async {
                              if (v &&
                                  !await DesktopLyricsService()
                                      .requestOverlay()) {
                                if (ctx.mounted)
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    const SnackBar(
                                      content: Text('请允许在其他应用上层显示歌词'),
                                    ),
                                  );
                                return;
                              }
                              if (ctx.mounted)
                                notifier.setDesktopLyricsEnabled(v);
                            }
                          : null,
                    ),
                  ],
                ),
                if (!supported)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      Platform.isLinux
                          ? DesktopLyricsService().unavailableHint
                          : '桌面歌词支持 Windows、macOS、Linux 和 Android。',
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  )
                else ...[
                  const SizedBox(height: 10),
                  Text(
                    '显示位置',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const LyricModePicker(),
                  if (!Platform.isMacOS ||
                      appearance.desktopLyricsMode != DesktopLyricsMode.taskbar)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('锁定位置并穿透点击'),
                      subtitle: const Text('关闭锁定时可直接按住歌词拖动位置'),
                      value: appearance.desktopLyricsLocked,
                      onChanged: (v) => notifier.setDesktopLyricsLocked(v),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(menuLyrics ? '菜单栏显示翻译' : '显示歌词翻译'),
                    subtitle: Text(menuLyrics ? '只影响菜单栏歌词' : '同时作用于播放页与桌面歌词'),
                    value: menuLyrics ? appearance.menuLyricsTranslation : appearance.showLyricTranslation,
                    onChanged: menuLyrics ? notifier.setMenuLyricsTranslation : notifier.setShowLyricTranslation,
                  ),
                  const LyricStylePicker(),
                  const LyricSizePicker(),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}

class LikedSongsNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    _load();
    return const {};
  }

  Future<void> _load() async {
    final user = NeteaseApiService().currentUser;
    if (user != null && user.userId > 0) {
      final ids = await NeteaseApiService().fetchLikeList(user.userId);
      state = ids;
    }
  }

  Future<void> refresh() => _load();

  Future<bool> toggleLike(String songId) async {
    if (songId.isEmpty) return false;
    final currentlyLiked = state.contains(songId);
    final nextLiked = !currentlyLiked;
    // Optimistic update
    final nextSet = Set<String>.from(state);
    if (nextLiked) {
      nextSet.add(songId);
    } else {
      nextSet.remove(songId);
    }
    state = nextSet;

    final ok = await NeteaseApiService().likeSong(songId, like: nextLiked);
    if (!ok) {
      // Revert if API rejected (e.g. not logged in)
      final reverted = Set<String>.from(state);
      if (currentlyLiked) {
        reverted.add(songId);
      } else {
        reverted.remove(songId);
      }
      state = reverted;
    }
    return ok;
  }
}

final likedSongsProvider = NotifierProvider<LikedSongsNotifier, Set<String>>(
  LikedSongsNotifier.new,
);

/// Hot & latest comments drawer inspired by YesPlayMusic & SPlayer.
Future<void> showSongCommentsSheet(
  BuildContext context, {
  required String songId,
  required String songTitle,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.68,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        builder: (context, scrollController) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
                child: Row(
                  children: [
                    Icon(Icons.forum_outlined, color: cs.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '歌曲评论 · $songTitle',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: FutureBuilder<List<SongComment>>(
                  future: NeteaseApiService().songComments(songId),
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final comments = snap.data ?? const [];
                    if (comments.isEmpty) {
                      return Center(
                        child: Text(
                          '暂无评论',
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      );
                    }
                    return ListView.separated(
                      controller: scrollController,
                      padding: const EdgeInsets.all(18),
                      itemCount: comments.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final c = comments[index];
                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: c.isHot
                                ? cs.primaryContainer.withAlpha(65)
                                : cs.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CachedImage(
                                    imageUrl: c.userAvatar,
                                    width: 32,
                                    height: 32,
                                    borderRadius: 16,
                                    pWidth: 80,
                                    pHeight: 80,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                c.userName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ),
                                            if (c.isHot) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 1,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: cs.primary,
                                                  borderRadius:
                                                      BorderRadius.circular(99),
                                                ),
                                                child: Text(
                                                  '热评',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: cs.onPrimary,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        Text(
                                          c.timeStr,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.thumb_up_alt_outlined,
                                    size: 14,
                                    color: cs.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${c.likedCount}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                c.content,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  height: 1.45,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

class LyricSizePicker extends ConsumerWidget {
  const LyricSizePicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(appearanceProvider);
    final notifier = ref.read(appearanceProvider.notifier);
    final embedded =
        Platform.isWindows &&
        style.desktopLyricsMode == DesktopLyricsMode.taskbar;
    final percent = style.taskbarFontPercent;
    final vertical = style.desktopLyricsMode == DesktopLyricsMode.vertical;
    final menuBar =
        Platform.isMacOS &&
        style.desktopLyricsMode == DesktopLyricsMode.taskbar;
    final length = menuBar ? style.lyricWidth.clamp(0, 40) : style.lyricWidth;
    final cross = style.crossSize;
    final font = style.activeFontSize.round();
    final mobile = Platform.isAndroid;
    final compactBar =
        !embedded && style.desktopLyricsMode == DesktopLyricsMode.taskbar;
    final minCross = mobile
        ? 64
        : vertical
        ? (font * 2.1 + 12).floor().clamp(110, 360)
        : (font * 2.45 + 40).floor();
    final autoCross = mobile
        ? (vertical ? 72 : 80)
        : vertical
        ? (font * 2.6 + 18).floor().clamp(110, 360)
        : (font * 3.5 + 52).floor();
    final crossValue = (cross == 0 ? autoCross : cross).clamp(minCross, 360);
    final unit = mobile
        ? 'dp'
        : Platform.isMacOS
        ? 'pt'
        : 'px';
    Widget control(
      String label,
      int value,
      int min,
      int max,
      ValueChanged<int> change,
      String tooltip,
      int reset,
    ) {
      return LayoutBuilder(
        builder: (context, box) {
          final compact = box.maxWidth < 340;
          final title = Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          );
          final bar = Row(
            children: [
              if (!compact) SizedBox(width: 158, child: title),
              Expanded(
                child: Slider(
                  value: value.clamp(min, max).toDouble(),
                  min: min.toDouble(),
                  max: max.toDouble(),
                  divisions: max - min,
                  label: label,
                  onChanged: (v) => change(v.round()),
                ),
              ),
              IconButton(
                tooltip: tooltip,
                onPressed: () => change(reset),
                icon: const Icon(Icons.restart_alt_rounded),
              ),
            ],
          );
          return compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title, bar],
                )
              : bar;
        },
      );
    }

    final lengthLabel = length == 0 ? '自动' : '$length%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (embedded)
          control(
            '任务栏高度的 $percent%',
            percent,
            30,
            60,
            notifier.setTaskbarFontPercent,
            '恢复推荐字号（40%）',
            40,
          )
        else if (!compactBar)
          control(
            mobile ? '悬浮字号 $font' : '悬浮字号 $font $unit',
            font,
            14,
            60,
            (v) => notifier.setDesktopLyricsFontSize(v.toDouble()),
            '恢复默认字号',
            22,
          ),
        control(
          vertical
              ? '竖排高度 · $lengthLabel'
              : embedded
              ? '任务栏宽度 · $lengthLabel'
              : compactBar
              ? (mobile ? '浮条宽度 · $lengthLabel' : '菜单栏最大宽度 · $lengthLabel')
              : '横排宽度 · $lengthLabel',
          length == 0
              ? (vertical
                    ? 65
                    : mobile
                    ? 90
                    : embedded
                    ? 35
                    : menuBar
                    ? 25
                    : 52)
              : length,
          10,
          menuBar ? 40 : 100,
          notifier.setLyricWidth,
          vertical ? '恢复自动高度' : '恢复自动宽度',
          0,
        ),
        if (!embedded && !compactBar)
          control(
            '${vertical ? '竖排宽度' : '横排高度'} · ${cross == 0 ? '自动' : '$crossValue $unit'}',
            crossValue,
            minCross,
            360,
            notifier.setCrossSize,
            vertical ? '恢复自动宽度' : '恢复自动高度',
            0,
          ),
        if (!embedded && !compactBar)
          Text(
            '长度按屏幕比例调整。为避免遮挡文字，最小尺寸会随字号变化。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (Platform.isAndroid || Platform.isMacOS)
          LyricLookPicker(
            mode: style.desktopLyricsMode,
            enabled: style.desktopLyricsEnabled,
          ),
        if (embedded)
          Text(
            '字号随任务栏高度调整。开启翻译后，原文和译文在同一行并排显示。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }
}

class LyricStylePicker extends ConsumerWidget {
  const LyricStylePicker({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(appearanceProvider);
    final notifier = ref.read(appearanceProvider.notifier);
    const outlines = {
      0xC80C0E14: '墨黑',
      0xFF203963: '深蓝',
      0xFF4E275C: '紫色',
      0xFF743039: '酒红',
      0xFF145246: '墨绿',
      0xFFFFFFFF: '白色',
    };
    return Wrap(
      spacing: 24,
      children: [
        TextButton.icon(
          icon: const Icon(Icons.font_download_outlined),
          label: Text(
            '字体 · ${_fontLabel(style.lyricFont)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onPressed: () async {
            final font = Platform.isLinux
                ? await DesktopLyricsService().pickSystemFont(style.lyricFont)
                : await showDialog<String>(
                    context: context,
                    builder: (_) => _FontDialog(current: style.lyricFont),
                  );
            if (font != null && context.mounted) {
              await notifier.setLyricStyle(font: font);
              SchedulerBinding.instance.scheduleFrame();
            }
          },
        ),
        if (Platform.isLinux &&
            style.lyricFont != 'Sans' &&
            style.lyricFont != 'Microsoft YaHei UI')
          TextButton(
            onPressed: () async {
              await notifier.setLyricStyle(font: 'Sans');
              SchedulerBinding.instance.scheduleFrame();
            },
            child: const Text('恢复默认字体'),
          ),
        if (Platform.isWindows || Platform.isLinux)
          DropdownButton<int>(
            value: style.lyricOutline,
            items: [
              for (final c in outlines.entries)
                DropdownMenuItem(
                  value: c.key,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, color: Color(c.key), size: 16),
                      Text(' 描边 · ${c.value}'),
                    ],
                  ),
                ),
            ],
            onChanged: (v) async {
              await notifier.setLyricStyle(outline: v);
              SchedulerBinding.instance.scheduleFrame();
            },
          ),
      ],
    );
  }
}

String _fontLabel(String name) => switch (name) {
  'Microsoft YaHei UI' => !Platform.isWindows ? '系统默认' : '微软雅黑',
  'SimSun' => '宋体',
  'KaiTi' => '楷体',
  'SimHei' => '黑体',
  'sans-serif' => '系统默认',
  'Sans' => '系统默认',
  'serif' => '衬线体',
  'Serif' => '衬线体',
  'monospace' => '等宽体',
  'Monospace' => '等宽体',
  _ => name,
};

Future<String?> pickPlayerFont(BuildContext context) => showDialog<String>(
  context:context,builder:(_)=>const _FontDialog(current:'',title:'选择歌词字体'),
);

class _FontDialog extends StatefulWidget {
  final String current;
  final String title;
  const _FontDialog({required this.current,this.title='桌面歌词字体'});
  @override
  State<_FontDialog> createState() => _FontDialogState();
}

class _FontDialogState extends State<_FontDialog> {
  final fonts = DesktopLyricsService().systemFonts();
  String query = '';
  @override
  Widget build(BuildContext context) {
    final standard = Platform.isAndroid
        ? 'sans-serif'
        : Platform.isLinux
        ? 'Sans'
        : 'Microsoft YaHei UI';
    final current =
        (Platform.isAndroid || Platform.isLinux) &&
            widget.current == 'Microsoft YaHei UI'
        ? standard
        : widget.current;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 520),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, standard),
                    child: const Text('恢复默认'),
                  ),
                ],
              ),
              TextField(
                decoration: const InputDecoration(
                  hintText: '搜索系统字体',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (s) =>
                    setState(() => query = s.trim().toLowerCase()),
              ),
              Expanded(
                child: FutureBuilder<List<String>>(
                  future: fonts,
                  builder: (_, snapshot) {
                    if (!snapshot.hasData)
                      return const Center(child: CircularProgressIndicator());
                    final list = snapshot.data!
                        .where(
                          (f) => '$f ${_fontLabel(f)}'.toLowerCase().contains(
                            query,
                          ),
                        )
                        .toList();
                    if (list.isEmpty)
                      return const Center(child: Text('没有匹配的字体'));
                    return ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final f = list[i];
                        final label = _fontLabel(f);
                        return ListTile(
                          selected: f == current,
                          title: Text(
                            label,
                            style: Platform.isLinux
                                ? null
                                : TextStyle(fontFamily: f),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: label == f ? null : Text(f),
                          trailing: f == current
                              ? const Icon(Icons.check_rounded)
                              : null,
                          onTap: () => Navigator.pop(context, f),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LyricModePicker extends ConsumerWidget {
  const LyricModePicker({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(appearanceProvider).desktopLyricsMode;
    final bar = Platform.isMacOS
        ? '菜单栏'
        : Platform.isAndroid
        ? '单行浮条'
        : '任务栏';
    final modes = Platform.isLinux
        ? const [DesktopLyricsMode.floating, DesktopLyricsMode.vertical]
        : DesktopLyricsMode.values;
    final selectedMode =
        Platform.isLinux && mode == DesktopLyricsMode.taskbar
        ? DesktopLyricsMode.floating
        : mode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final m in modes)
              ChoiceChip(
                label: Text(
                  m == DesktopLyricsMode.taskbar
                      ? bar
                      : m == DesktopLyricsMode.vertical
                      ? '竖排'
                      : '横排',
                ),
                selected: m == selectedMode,
                onSelected: (_) => ref
                    .read(appearanceProvider.notifier)
                    .setDesktopLyricsMode(m),
              ),
          ],
        ),
        if (!Platform.isLinux && mode == DesktopLyricsMode.taskbar)
          Text(
            Platform.isMacOS
                ? '点击菜单栏歌词可控制播放。宽度受菜单栏剩余空间限制。'
                : Platform.isAndroid
                ? '浮条默认靠近屏幕顶部，可拖动。开启下方通知选项后，播放时也能在通知栏看歌词。'
                : mode.description,
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }
}

class LyricLookPicker extends StatelessWidget {
  const LyricLookPicker({super.key, required this.mode, required this.enabled});
  final DesktopLyricsMode mode;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final menu = Platform.isMacOS && mode == DesktopLyricsMode.taskbar;
    final vertical = mode == DesktopLyricsMode.vertical;
    return ListenableBuilder(
      listenable: lyricLook,
      builder: (context, _) {
        final v = lyricLook.values(mode.id, menu: menu);
        void change(String k, num n) => lyricLook.set(mode.id, k, n);
        Widget slider(String key, String label, int min, int max, String unit) {
          final n = v[key]!.toInt().clamp(min, max);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$label  $n$unit'),
              Slider(
                value: n.toDouble(),
                min: min.toDouble(),
                max: max.toDouble(),
                divisions: max - min,
                label: '$n$unit',
                onChanged: (x) => change(
                  key,
                  key == 'fontSize' ? x.roundToDouble() : x.round(),
                ),
              ),
            ],
          );
        }

        Widget palette(String key, String title) {
          final colors = <int, String>{
            if (key == 'ink') 0: '默认',
            0xffffffff: '白',
            0xff161822: '墨黑',
            0xff8dccff: '晴蓝',
            0xffb0f8d8: '薄荷',
            0xffffdc91: '杏黄',
            0xffffabc6: '樱粉',
            0xffc6afff: '浅紫',
          };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title),
              Wrap(
                children: [
                  IconButton(
                    tooltip:'自定义$title',
                    icon:Icon(Icons.colorize_rounded,color:colors.containsKey(v[key])?null:Color(v[key]!.toInt())),
                    onPressed:()async{
                      final current=v[key]!.toInt();
                      final selected=await pickAppColor(context,current==0?Colors.white:Color(current));
                      if(selected!=null && context.mounted) change(key,selected.toARGB32());
                    },
                  ),
                  for (final c in colors.entries)
                    Semantics(
                      selected: v[key] == c.key,
                      child: IconButton(
                        tooltip: '$title · ${c.value}',
                        onPressed: () => change(key, c.key),
                        icon: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(c.key),
                            border: Border.all(
                              color: Theme.of(context).dividerColor,
                            ),
                          ),
                          child: Icon(
                            v[key] == c.key
                                ? Icons.check_rounded
                                : c.key == 0
                                ? Icons.auto_awesome_outlined
                                : null,
                            size: 18,
                            color: c.key == 0
                                ? null
                                : c.key == 0xff161822
                                ? Colors.white
                                : Colors.black,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        }

        final alignment = vertical ? ['顶部', '居中', '底部'] : ['靠左', '居中', '靠右'];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Divider(),
            if (v.containsKey('fontSize'))
              slider(
                'fontSize',
                menu ? '菜单栏字号' : '浮条字号',
                10,
                menu ? 17 : 32,
                menu ? ' pt' : ' sp',
              ),
            if (v.containsKey('crossSize'))
              slider('crossSize', '浮条高度', 24, 120, ' dp'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('加粗文字'),
              value: v['bold'] == 1,
              onChanged: (b) => change('bold', b ? 1 : 0),
            ),
            palette('ink', '文字颜色'),
            if (!menu) ...[
              palette('paper', '背景颜色'),
              slider('opacity', '背景不透明度', 0, 100, '%'),
              slider('radius', '背景圆角', 0, 48, Platform.isMacOS ? ' pt' : ' dp'),
              Wrap(
                spacing: 8,
                children: [
                  for (int i = 0; i < 3; i++)
                    ChoiceChip(
                      label: Text(alignment[i]),
                      selected: v['align'] == i,
                      onSelected: (_) => change('align', i),
                    ),
                ],
              ),
              if (Platform.isAndroid)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('同步到通知栏'),
                  subtitle: const Text('播放时显示静默歌词通知，需允许应用通知'),
                  value: v['notify'] == 1,
                  onChanged: (b) => change('notify', b ? 1 : 0),
                ),
            ],
            Wrap(
              spacing: 8,
              children: [
                if (!menu)
                  TextButton(
                    onPressed: enabled
                        ? DesktopLyricsService().resetPosition
                        : null,
                    child: const Text('恢复默认位置'),
                  ),
                TextButton(
                  onPressed: () => lyricLook.reset(mode.id),
                  child: const Text('重置本模式外观'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
