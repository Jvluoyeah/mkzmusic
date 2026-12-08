import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/pages/user/provider.dart';
import 'package:mikazsukis_playlist/router/app_router.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:mikazsukis_playlist/widgets/player_sheets.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';

String _sanitizeFileName(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
  return cleaned.isEmpty ? 'track' : cleaned;
}

Future<Directory> _resolveDownloadDir([String? subFolder]) async {
  Directory baseDir;
  try {
    if (!kIsWeb && Platform.isAndroid) {
      final dlDirs = await getExternalStorageDirectories(
        type: StorageDirectory.downloads,
      );
      baseDir = (dlDirs != null && dlDirs.isNotEmpty)
          ? dlDirs.first
          : (await getExternalStorageDirectory()) ??
              await getApplicationDocumentsDirectory();
    } else {
      baseDir = (await getDownloadsDirectory()) ??
          await getApplicationDocumentsDirectory();
    }
  } catch (_) {
    baseDir = await getApplicationDocumentsDirectory();
  }
  final targetPath = subFolder == null || subFolder.isEmpty
      ? '${baseDir.path}${Platform.pathSeparator}MikazsukiPlaylist'
      : '${baseDir.path}${Platform.pathSeparator}MikazsukiPlaylist${Platform.pathSeparator}${_sanitizeFileName(subFolder)}';
  final dir = Directory(targetPath);
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  return dir;
}

Future<String?> downloadSingleSong(
  MediaItem song, {
  String? subFolder,
}) async {
  final api = NeteaseApiService();
  final info = await api.songPlayInfo(song.id);
  if (info.url.isEmpty) return null;

  final dir = await _resolveDownloadDir(subFolder);
  final ext = info.type.trim().isNotEmpty ? info.type.trim().toLowerCase() : 'mp3';
  final artist = (song.artist ?? '').trim();
  final baseName = _sanitizeFileName(
    artist.isNotEmpty ? '${song.title} - $artist' : song.title,
  );
  final filePath = '${dir.path}${Platform.pathSeparator}$baseName.$ext';

  final dio = Dio(BaseOptions(headers: kNeteaseMediaHeaders));
  await dio.download(info.url, filePath);

  // Also download .lrc alongside the audio file when available
  try {
    final lyrics = await api.songLyric(song.id);
    if (lyrics.isNotEmpty) {
      final sb = StringBuffer();
      for (final line in lyrics) {
        final mins = line.timestamp.inMinutes.toString().padLeft(2, '0');
        final secs = (line.timestamp.inSeconds % 60).toString().padLeft(2, '0');
        final ms =
            ((line.timestamp.inMilliseconds % 1000) ~/ 10).toString().padLeft(2, '0');
        sb.writeln('[$mins:$secs.$ms]${line.text}');
        if (line.translation != null && line.translation!.isNotEmpty) {
          sb.writeln('[$mins:$secs.$ms]${line.translation}');
        }
      }
      final lrcFile = File('${dir.path}${Platform.pathSeparator}$baseName.lrc');
      await lrcFile.writeAsString(sb.toString());
    }
  } catch (_) {}

  return filePath;
}

Future<void> _openInFileExplorer(String path) async {
  if (kIsWeb) return;
  try {
    if (Platform.isWindows) {
      final isFile = File(path).existsSync();
      await Process.run(
        'explorer.exe',
        isFile ? ['/select,', path] : [path],
      );
    } else if (Platform.isMacOS) {
      await Process.run('open', ['-R', path]);
    }
  } catch (_) {}
}

void _showToast(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      action: (actionLabel != null && onAction != null)
          ? SnackBarAction(label: actionLabel, onPressed: onAction)
          : null,
    ),
  );
}

Future<void> _showAddToPlaylistDialog(
  BuildContext context,
  WidgetRef ref,
  MediaItem song,
) async {
  if (!NeteaseApiService().hasCookie) {
    _showToast(context, '请先登录网易云账号后再收藏到歌单');
    return;
  }
  final user =
      NeteaseApiService().currentUser ?? await NeteaseApiService().fetchUserAccount();
  if (user == null) {
    if (context.mounted) _showToast(context, '获取账号信息失败，请重新登录');
    return;
  }
  final playlists = await NeteaseApiService().userPlaylists(user.userId);
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
              child: Row(
                children: [
                  Text(
                    '收藏《${song.title}》到歌单',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: playlists.length,
                itemBuilder: (context, index) {
                  final pl = playlists[index];
                  return ListTile(
                    leading: CachedImage(
                      imageUrl: pl.picUrl,
                      width: 44,
                      height: 44,
                      borderRadius: 10,
                      pWidth: 120,
                      pHeight: 120,
                    ),
                    title: Text(pl.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${pl.trackCount} 首歌曲'),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      final ok = await NeteaseApiService().addTrackToPlaylist(
                        playlistId: pl.id,
                        songId: song.id,
                      );
                      ref.invalidate(userLibraryProvider);
                      if (context.mounted) {
                        _showToast(
                          context,
                          ok ? '已收藏到《${pl.name}》' : '收藏失败（可能无编辑权限或歌曲已存在）',
                        );
                      }
                    },
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}

enum _SongAction {
  playNow,
  playNext,
  addToQueue,
  toggleLike,
  addToPlaylist,
  download,
  comments,
  searchArtist,
  copyInfo,
  copyLink,
}

Future<void> showSongContextMenu({
  required BuildContext context,
  required WidgetRef ref,
  required Offset globalPosition,
  required MediaItem song,
  VoidCallback? onPlayNow,
}) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final cs = Theme.of(context).colorScheme;
  final isLiked = ref.read(likedSongsProvider).contains(song.id);
  final artist = (song.artist ?? '').trim();

  final action = await showMenu<_SongAction>(
    context: context,
    position: RelativeRect.fromRect(
      Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
      Offset.zero & overlay.size,
    ),
    color: cs.surfaceContainerHigh,
    elevation: 10,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: cs.outlineVariant.withAlpha(110)),
    ),
    items: [
      const PopupMenuItem(
        value: _SongAction.playNow,
        child: _MenuRow(icon: Icons.play_arrow_rounded, label: '立即播放'),
      ),
      const PopupMenuItem(
        value: _SongAction.playNext,
        child: _MenuRow(icon: Icons.queue_play_next_rounded, label: '下一首播放'),
      ),
      const PopupMenuItem(
        value: _SongAction.addToQueue,
        child: _MenuRow(icon: Icons.playlist_add_rounded, label: '加入播放列表末尾'),
      ),
      const PopupMenuDivider(height: 8),
      PopupMenuItem(
        value: _SongAction.toggleLike,
        child: _MenuRow(
          icon: isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          label: isLiked ? '取消红心喜欢' : '添加到我喜欢的音乐',
          iconColor: isLiked ? Colors.redAccent : null,
        ),
      ),
      const PopupMenuItem(
        value: _SongAction.addToPlaylist,
        child: _MenuRow(icon: Icons.library_add_outlined, label: '收藏到我的歌单...'),
      ),
      const PopupMenuItem(
        value: _SongAction.download,
        child: _MenuRow(icon: Icons.download_rounded, label: '下载歌曲（含歌词）'),
      ),
      const PopupMenuDivider(height: 8),
      const PopupMenuItem(
        value: _SongAction.comments,
        child: _MenuRow(icon: Icons.forum_outlined, label: '查看歌曲热评'),
      ),
      if (artist.isNotEmpty)
        PopupMenuItem(
          value: _SongAction.searchArtist,
          child: _MenuRow(
            icon: Icons.person_search_rounded,
            label: '搜索歌手：$artist',
          ),
        ),
      const PopupMenuItem(
        value: _SongAction.copyInfo,
        child: _MenuRow(icon: Icons.copy_rounded, label: '复制歌名与歌手'),
      ),
      const PopupMenuItem(
        value: _SongAction.copyLink,
        child: _MenuRow(icon: Icons.link_rounded, label: '复制网易云链接'),
      ),
    ],
  );

  if (action == null || !context.mounted) return;
  final handler = MikazsukiMusicHandler();

  switch (action) {
    case _SongAction.playNow:
      if (onPlayNow != null) {
        onPlayNow();
      } else {
        await handler.updateQueue([song], index: 0, queueName: 'single');
      }
      break;
    case _SongAction.playNext:
      await handler.insertNext(song);
      if (context.mounted) _showToast(context, '已设为下一首播放：《${song.title}》');
      break;
    case _SongAction.addToQueue:
      await handler.addToQueue(song);
      if (context.mounted) _showToast(context, '已添加到播放列表：《${song.title}》');
      break;
    case _SongAction.toggleLike:
      final ok = await ref.read(likedSongsProvider.notifier).toggleLike(song.id);
      if (context.mounted) {
        _showToast(
          context,
          ok ? (isLiked ? '已取消喜欢' : '已添加到我喜欢的音乐') : '请先登录网易云账号',
        );
      }
      break;
    case _SongAction.addToPlaylist:
      await _showAddToPlaylistDialog(context, ref, song);
      break;
    case _SongAction.download:
      _showToast(context, '正在下载《${song.title}》...');
      try {
        final savedPath = await downloadSingleSong(song);
        if (!context.mounted) return;
        if (savedPath != null) {
          _showToast(
            context,
            '下载完成：$savedPath',
            actionLabel: !kIsWeb && (Platform.isWindows || Platform.isMacOS)
                ? '打开目录'
                : null,
            onAction: () => _openInFileExplorer(savedPath),
          );
        } else {
          _showToast(context, '下载失败：无法获取音源（可能为 VIP 歌曲）');
        }
      } catch (e) {
        if (context.mounted) _showToast(context, '下载出错: $e');
      }
      break;
    case _SongAction.comments:
      await showSongCommentsSheet(
        context,
        songId: song.id,
        songTitle: song.title,
      );
      break;
    case _SongAction.searchArtist:
      final firstArtist = artist.split('/').first.trim();
      if (firstArtist.isNotEmpty) {
        context.go(AppRouter.search, extra: firstArtist);
      }
      break;
    case _SongAction.copyInfo:
      final info = artist.isNotEmpty ? '${song.title} - $artist' : song.title;
      await Clipboard.setData(ClipboardData(text: info));
      if (context.mounted) _showToast(context, '已复制：$info');
      break;
    case _SongAction.copyLink:
      final link = 'https://music.163.com/#/song?id=${song.id}';
      await Clipboard.setData(ClipboardData(text: link));
      if (context.mounted) _showToast(context, '已复制歌曲链接');
      break;
  }
}

/// Wraps any song row/tile to trigger the MD3E context menu on desktop right-click
/// or mobile long-press.
class SongContextMenuRegion extends ConsumerWidget {
  final MediaItem song;
  final VoidCallback? onPlayNow;
  final Widget child;

  const SongContextMenuRegion({
    super.key,
    required this.song,
    required this.child,
    this.onPlayNow,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapDown: (details) => showSongContextMenu(
        context: context,
        ref: ref,
        globalPosition: details.globalPosition,
        song: song,
        onPlayNow: onPlayNow,
      ),
      onLongPressStart: (details) => showSongContextMenu(
        context: context,
        ref: ref,
        globalPosition: details.globalPosition,
        song: song,
        onPlayNow: onPlayNow,
      ),
      child: child,
    );
  }
}

// ==================== Playlist Right-Click Context Menu ====================

enum _PlaylistAction {
  open,
  playAll,
  appendAll,
  downloadAll,
  copyName,
  copyLink,
}

Future<void> showPlaylistContextMenu({
  required BuildContext context,
  required Offset globalPosition,
  required PlaylistBrief playlist,
}) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final cs = Theme.of(context).colorScheme;

  final action = await showMenu<_PlaylistAction>(
    context: context,
    position: RelativeRect.fromRect(
      Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
      Offset.zero & overlay.size,
    ),
    color: cs.surfaceContainerHigh,
    elevation: 10,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: cs.outlineVariant.withAlpha(110)),
    ),
    items: const [
      PopupMenuItem(
        value: _PlaylistAction.open,
        child: _MenuRow(icon: Icons.open_in_new_rounded, label: '打开歌单详情'),
      ),
      PopupMenuItem(
        value: _PlaylistAction.playAll,
        child: _MenuRow(icon: Icons.play_circle_outline_rounded, label: '立即播放全部'),
      ),
      PopupMenuItem(
        value: _PlaylistAction.appendAll,
        child: _MenuRow(icon: Icons.playlist_add_rounded, label: '全部加入播放列表'),
      ),
      PopupMenuDivider(height: 8),
      PopupMenuItem(
        value: _PlaylistAction.downloadAll,
        child: _MenuRow(icon: Icons.download_for_offline_outlined, label: '批量下载歌单歌曲'),
      ),
      PopupMenuDivider(height: 8),
      PopupMenuItem(
        value: _PlaylistAction.copyName,
        child: _MenuRow(icon: Icons.copy_rounded, label: '复制歌单名称'),
      ),
      PopupMenuItem(
        value: _PlaylistAction.copyLink,
        child: _MenuRow(icon: Icons.link_rounded, label: '复制网易云歌单链接'),
      ),
    ],
  );

  if (action == null || !context.mounted) return;

  switch (action) {
    case _PlaylistAction.open:
      context.push(AppRouter.playlist, extra: playlist.id);
      break;
    case _PlaylistAction.playAll:
      _showToast(context, '正在加载歌单《${playlist.name}》...');
      try {
        final detail = await NeteaseApiService().playlistDetail(playlist.id);
        if (detail.tracks.isNotEmpty) {
          await MikazsukiMusicHandler().updateQueue(
            detail.tracks,
            index: 0,
            queueName: 'playlist-${playlist.id}',
          );
        }
      } catch (e) {
        if (context.mounted) _showToast(context, '加载失败: $e');
      }
      break;
    case _PlaylistAction.appendAll:
      _showToast(context, '正在将《${playlist.name}》加入播放列表...');
      try {
        final detail = await NeteaseApiService().playlistDetail(playlist.id);
        if (detail.tracks.isNotEmpty) {
          await MikazsukiMusicHandler().appendQueue(detail.tracks);
          if (context.mounted) {
            _showToast(
              context,
              '已将 ${detail.tracks.length} 首歌曲添加到播放列表',
            );
          }
        }
      } catch (e) {
        if (context.mounted) _showToast(context, '添加失败: $e');
      }
      break;
    case _PlaylistAction.downloadAll:
      _showToast(context, '开始批量下载歌单《${playlist.name}》（前 30 首）...');
      try {
        final detail = await NeteaseApiService().playlistDetail(playlist.id);
        final targets = detail.tracks.take(30).toList();
        int okCount = 0;
        String? lastPath;
        for (final song in targets) {
          try {
            final p = await downloadSingleSong(song, subFolder: playlist.name);
            if (p != null) {
              okCount++;
              lastPath = p;
            }
          } catch (_) {}
        }
        if (context.mounted) {
          _showToast(
            context,
            '歌单下载完成：成功 $okCount / ${targets.length} 首',
            actionLabel: lastPath != null &&
                    !kIsWeb &&
                    (Platform.isWindows || Platform.isMacOS)
                ? '打开目录'
                : null,
            onAction: lastPath != null
                ? () => _openInFileExplorer(File(lastPath!).parent.path)
                : null,
          );
        }
      } catch (e) {
        if (context.mounted) _showToast(context, '批量下载出错: $e');
      }
      break;
    case _PlaylistAction.copyName:
      await Clipboard.setData(ClipboardData(text: playlist.name));
      if (context.mounted) _showToast(context, '已复制歌单名：${playlist.name}');
      break;
    case _PlaylistAction.copyLink:
      final link = 'https://music.163.com/#/playlist?id=${playlist.id}';
      await Clipboard.setData(ClipboardData(text: link));
      if (context.mounted) _showToast(context, '已复制歌单链接');
      break;
  }
}

/// Wraps any playlist card to trigger the MD3E context menu on desktop right-click
/// or mobile long-press.
class PlaylistContextMenuRegion extends StatelessWidget {
  final PlaylistBrief playlist;
  final Widget child;

  const PlaylistContextMenuRegion({
    super.key,
    required this.playlist,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapDown: (details) => showPlaylistContextMenu(
        context: context,
        globalPosition: details.globalPosition,
        playlist: playlist,
      ),
      onLongPressStart: (details) => showPlaylistContextMenu(
        context: context,
        globalPosition: details.globalPosition,
        playlist: playlist,
      ),
      child: child,
    );
  }
}

/// Touch-friendly trailing "more" button that opens the song context menu
/// anchored right at the button (great for Android phones & tablets).
class SongMoreButton extends ConsumerWidget {
  final MediaItem song;
  final VoidCallback? onPlayNow;
  final double iconSize;

  const SongMoreButton({
    super.key,
    required this.song,
    this.onPlayNow,
    this.iconSize = 20,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      tooltip: '更多操作',
      visualDensity: VisualDensity.compact,
      icon: Icon(Icons.more_vert_rounded, size: iconSize),
      onPressed: () {
        final box = context.findRenderObject() as RenderBox?;
        final pos = box != null
            ? box.localToGlobal(Offset(box.size.width, box.size.height))
            : Offset(MediaQuery.sizeOf(context).width - 24, 240);
        showSongContextMenu(
          context: context,
          ref: ref,
          globalPosition: pos,
          song: song,
          onPlayNow: onPlayNow,
        );
      },
    );
  }
}

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? iconColor;

  const _MenuRow({
    required this.icon,
    required this.label,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 18, color: iconColor ?? cs.onSurfaceVariant),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}
