import '../common/music_storage.dart';
import 'dart:io';
import '../pages/catalog.dart';
import 'sleep_timer.dart';

import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/common/app_update_service.dart';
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
  return cleaned.isEmpty || cleaned == '.' || cleaned == '..' ? 'track' : cleaned;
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
  String? level,
}) async {
  final api = NeteaseApiService();
  final info = await api.songPlayInfo(song.id, level: level);
  if (info.url.isEmpty) return null;

  final folder = await MusicStorage.folder();
  final export = Platform.isAndroid && folder.isNotEmpty;
  final group = subFolder == null || subFolder.isEmpty ? '' : _sanitizeFileName(subFolder);
  final dir = export
      ? await (await getTemporaryDirectory()).createTemp('lunote-song-')
      : folder.isEmpty
          ? await _resolveDownloadDir(group)
          : Directory('${await MusicStorage.display(folder)}${Platform.pathSeparator}$group');
  try {
    if (!await dir.exists()) await dir.create(recursive: true);
    final saved = await _downloadFiles(song, api, info, dir);
    if (!export) return saved;
    Future<void> copy(String path) => MusicStorage.channel.invokeMethod<void>(
      'export', {'tree': folder, 'group': group, 'path': path},
    );
    await copy(saved);
    final lyric = '${saved.substring(0, saved.lastIndexOf("."))}.lrc';
    if (await File(lyric).exists()) {
      try {
        await copy(lyric);
      } on PlatformException {
        // The song is already saved even when the provider rejects sidecars.
      }
    }
    return '${await MusicStorage.display(folder)}/${group.isEmpty ? "" : "$group/"}${File(saved).uri.pathSegments.last}';
  } finally {
    if (export) await dir.delete(recursive: true);
  }
}

Future<String> _downloadFiles(
  MediaItem song,
  NeteaseApiService api,
  SongPlayInfo info,
  Directory dir,
) async {
  final ext = RegExp(r'^[a-zA-Z0-9]{1,10}$').hasMatch(info.type.trim()) ? info.type.trim().toLowerCase() : 'mp3';
  final artist = (song.artist ?? '').trim();
  final original = _sanitizeFileName(
    artist.isNotEmpty ? '${song.title} - $artist' : song.title,
  );
  final prefix = '${dir.path}${Platform.pathSeparator}';
  var baseName = original;
  var suffix = 1;
  while (await FileSystemEntity.type('$prefix$baseName.$ext', followLinks: false) != FileSystemEntityType.notFound ||
      await FileSystemEntity.type('$prefix$baseName.lrc', followLinks: false) != FileSystemEntityType.notFound) {
    baseName = '$original (${++suffix})';
  }
  final filePath = '$prefix$baseName.$ext';
  await File(filePath).create(exclusive: true);

  final dio = Dio(BaseOptions(headers: kNeteaseMediaHeaders));
  try {
    await dio.download(info.url, filePath);
  } catch (_) {
    final partial = File(filePath);
    if (await partial.exists()) await partial.delete();
    rethrow;
  } finally {
    dio.close();
  }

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
      await lrcFile.create(exclusive: true);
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
  directLink,
  comments,
  artist,
  album,
  mv,
  sleep,
  desktopLyrics,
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

  final online = !song.id.startsWith('file:');
  final inMultiRoom = MikazsukiMusicHandler().roomRequest != null;
  final albumId = song.extras?['albumId'] as int? ?? 0;
  final mv = song.extras?['mv'] as int? ?? 0;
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
      if (inMultiRoom && online)
        const PopupMenuItem(
          value: _SongAction.playNow,
          child: _MenuRow(icon: Icons.groups_rounded, label: '推送到多人房间'),
        ),
      if (!inMultiRoom) ...[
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
      ],
      const PopupMenuDivider(height: 8),
      const PopupMenuItem(
        value: _SongAction.sleep,
        child: _MenuRow(icon: Icons.bedtime_outlined, label: '睡眠定时器'),
      ),
      if (!kIsWeb && (Platform.isAndroid || Platform.isMacOS))
        const PopupMenuItem(
          value: _SongAction.desktopLyrics,
          child: _MenuRow(icon: Icons.lyrics_outlined, label: '桌面歌词设置'),
        ),
      if (online) ...[
        const PopupMenuItem(
          value: _SongAction.artist,
          child: _MenuRow(icon: Icons.person_outline, label: '查看歌手'),
        ),
        if (albumId > 0)
          const PopupMenuItem(
            value: _SongAction.album,
            child: _MenuRow(icon: Icons.album_outlined, label: '查看专辑'),
          ),
        if (mv > 0)
          const PopupMenuItem(
            value: _SongAction.mv,
            child: _MenuRow(icon: Icons.music_video, label: '播放 MV'),
          ),
        PopupMenuItem(
          value: _SongAction.toggleLike,
          child: _MenuRow(
            icon: isLiked
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            label: isLiked ? '取消红心喜欢' : '添加到我喜欢的音乐',
            iconColor: isLiked ? Colors.redAccent : null,
          ),
        ),
        const PopupMenuItem(
          value: _SongAction.addToPlaylist,
          child: _MenuRow(
            icon: Icons.library_add_outlined,
            label: '收藏到我的歌单...',
          ),
        ),
        const PopupMenuItem(
          value: _SongAction.download,
          child: _MenuRow(icon: Icons.download_rounded, label: '下载歌曲（含歌词）'),
        ),
        const PopupMenuItem(
          value: _SongAction.directLink,
          child: _MenuRow(icon: Icons.audio_file_outlined, label: '获取音频直链'),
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
      ],
      const PopupMenuItem(
        value: _SongAction.copyInfo,
        child: _MenuRow(icon: Icons.copy_rounded, label: '复制歌名与歌手'),
      ),
      if (online)
        const PopupMenuItem(
          value: _SongAction.copyLink,
          child: _MenuRow(icon: Icons.link_rounded, label: '复制网易云链接'),
        ),
    ],
  );

  if (action == null || !context.mounted) return;
  final handler = MikazsukiMusicHandler();

  switch (action) {
    case _SongAction.desktopLyrics:
      await showDesktopLyricsSheet(context);
      break;
    case _SongAction.sleep:
      showSleepTimer(context);
      break;
    case _SongAction.artist:
      await openArtist(context, song);
      break;
    case _SongAction.album:
      openAlbum(context, albumId);
      break;
    case _SongAction.mv:
      context.push(AppRouter.mv, extra: mv);
      break;
    case _SongAction.playNow:
      if (handler.roomRequest != null) {
        await handler.roomRequest!(song.id);
      } else if (onPlayNow != null) {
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
        if (context.mounted) _showToast(context, '下载失败，请检查网络和下载目录权限');
      }
      break;
    case _SongAction.directLink:
      await showSongDirectLinkDialog(context, song);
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
        if (context.mounted) _showToast(context, '批量下载失败，请检查网络和下载目录权限');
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

/// Opens a dialog that fetches and displays the direct audio stream/download URL
/// for [song], allowing the user to switch quality tiers, copy the link, open in browser, or download.
Future<void> showSongDirectLinkDialog(
  BuildContext context,
  MediaItem song,
) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => _SongDirectLinkDialog(song: song),
  );
}

class _SongDirectLinkDialog extends StatefulWidget {
  final MediaItem song;

  const _SongDirectLinkDialog({required this.song});

  @override
  State<_SongDirectLinkDialog> createState() => _SongDirectLinkDialogState();
}

class _SongDirectLinkDialogState extends State<_SongDirectLinkDialog> {
  static const List<(String id, String label)> _qualities = [
    ('standard', '标准'),
    ('exhigh', '极高'),
    ('lossless', '无损'),
    ('hires', 'Hi-Res'),
    ('jymaster', '母带'),
  ];

  late String _selectedLevel;
  bool _loading = true;
  bool _downloading = false;
  SongPlayInfo? _info;
  String? _error;

  @override
  void initState() {
    super.initState();
    final current = NeteaseApiService().audioLevel;
    _selectedLevel = _qualities.any((q) => q.$1 == current) ? current : 'exhigh';
    _fetchLink(_selectedLevel);
  }

  Future<void> _fetchLink(String level) async {
    setState(() {
      _selectedLevel = level;
      _loading = true;
      _error = null;
    });
    try {
      final info = await NeteaseApiService().songPlayInfo(
        widget.song.id,
        level: level,
      );
      if (!mounted) return;
      if (info.url.isEmpty) {
        setState(() {
          _loading = false;
          _info = null;
          _error = '未能获取该音质的音频直链（可能为 VIP 歌曲或暂无版权）';
        });
        return;
      }
      setState(() {
        _loading = false;
        _info = info;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _info = null;
        _error = '获取直链失败，请检查网络连接后重试';
      });
    }
  }

  Future<void> _downloadSelected() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      final saved = await downloadSingleSong(
        widget.song,
        level: _selectedLevel,
      );
      if (!mounted) return;
      if (saved != null) {
        _showToast(
          context,
          '已下载《${widget.song.title}》',
          actionLabel: !kIsWeb && (Platform.isWindows || Platform.isMacOS)
              ? '打开目录'
              : null,
          onAction: () => _openInFileExplorer(saved),
        );
      } else {
        _showToast(context, '下载失败：无法获取音源');
      }
    } catch (_) {
      if (mounted) _showToast(context, '下载失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final info = _info;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      title: Row(
        children: [
          CachedImage(
            imageUrl: widget.song.artUri?.toString() ?? '',
            width: 42,
            height: 42,
            borderRadius: 12,
            pWidth: 160,
            pHeight: 160,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                Text(
                  widget.song.artist ?? '获取音频直链',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '选择音质',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _qualities.map((q) {
                  return ChoiceChip(
                    label: Text(q.$2, style: const TextStyle(fontSize: 12.5)),
                    selected: _selectedLevel == q.$1,
                    shape: const StadiumBorder(),
                    onSelected: _loading ? null : (_) => _fetchLink(q.$1),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cs.errorContainer.withAlpha(160),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      fontSize: 13,
                      color: cs.onErrorContainer,
                    ),
                  ),
                )
              else if (info != null) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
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
                        info.qualityBadge,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                    ),
                    if (info.formattedSize.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          info.formattedSize,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: cs.outlineVariant.withAlpha(110),
                    ),
                  ),
                  child: SelectableText(
                    info.url,
                    maxLines: 5,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '提示：直链由云音乐临时签发，通常在数十分钟内有效。',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
        if (info != null && info.url.isNotEmpty) ...[
          OutlinedButton.icon(
            onPressed: () async {
              final opened =
                  await AppUpdateService().openExternalUrl(info.url);
              if (!opened && context.mounted) {
                await Clipboard.setData(ClipboardData(text: info.url));
                if (context.mounted) _showToast(context, '已复制音频直链');
              }
            },
            icon: const Icon(Icons.open_in_browser_rounded, size: 17),
            label: const Text('浏览器打开'),
          ),
          OutlinedButton.icon(
            onPressed: _downloading ? null : _downloadSelected,
            icon: _downloading
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download_rounded, size: 17),
            label: const Text('下载'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: info.url));
              if (context.mounted) _showToast(context, '已复制音频直链');
            },
            icon: const Icon(Icons.copy_rounded, size: 17),
            label: const Text('复制直链'),
          ),
        ],
      ],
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
