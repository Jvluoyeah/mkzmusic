import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../common/mikazsuki_music_handler.dart';
import '../../common/netease_api_service.dart';
import '../../router/app_router.dart';
import '../../widgets/cache_image.dart';
import '../../widgets/md3e_components.dart';
import '../../widgets/song_context_menu.dart';

typedef CloudDriveLoader =
    Future<CloudDriveResult> Function({int limit, int offset});
typedef CloudDriveUploader =
    Future<CloudUploadResult> Function(
      File file, {
      String? songName,
      String? artist,
      String? album,
      void Function(double progress, String stage)? onProgress,
    });
typedef CloudDriveDeleter =
    Future<({bool ok, String message})> Function(List<String> songIds);
typedef CloudDriveDownloader =
    Future<String?> Function(MediaItem song, {String? subFolder});

class CloudDrivePage extends StatefulWidget {
  final CloudDriveLoader? loader;
  final CloudDriveUploader? uploader;
  final CloudDriveDeleter? deleter;
  final CloudDriveDownloader? downloader;
  final bool? isLoggedInOverride;

  const CloudDrivePage({
    super.key,
    this.loader,
    this.uploader,
    this.deleter,
    this.downloader,
    this.isLoggedInOverride,
  });

  @override
  State<CloudDrivePage> createState() => _CloudDrivePageState();
}

class _CloudDrivePageState extends State<CloudDrivePage> {
  static const int _pageSize = 50;

  final TextEditingController _filter = TextEditingController();
  final List<MediaItem> _tracks = [];
  final Set<String> _selectedIds = {};

  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _manageMode = false;
  bool _busyTask = false;
  double _taskProgress = 0.0;
  String _taskStatus = '';
  int _totalCount = 0;
  int _usedBytes = 0;
  int _maxBytes = 0;
  String? _error;

  bool get _loggedIn =>
      widget.isLoggedInOverride ?? NeteaseApiService().hasCookie;

  CloudDriveLoader get _loadPage =>
      widget.loader ?? NeteaseApiService().getUserCloud;

  CloudDriveUploader get _uploadSong =>
      widget.uploader ?? NeteaseApiService().uploadUserCloudSong;

  CloudDriveDeleter get _deleteSongs =>
      widget.deleter ?? NeteaseApiService().deleteUserCloudSongs;

  CloudDriveDownloader get _downloadSong =>
      widget.downloader ??
      (song, {subFolder}) => downloadSingleSong(song, subFolder: subFolder);

  @override
  void initState() {
    super.initState();
    if (_loggedIn) {
      _refresh();
    }
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _refresh() async {
    if (_loading) return;
    if (!_loggedIn) {
      setState(() {
        _tracks.clear();
        _selectedIds.clear();
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _loadPage(limit: _pageSize, offset: 0);
      if (!mounted) return;
      setState(() {
        _tracks
          ..clear()
          ..addAll(page.tracks);
        _selectedIds.removeWhere((id) => !_tracks.any((t) => t.id == id));
        _totalCount = page.count > 0 ? page.count : _tracks.length;
        _usedBytes = page.usedBytes;
        _maxBytes = page.maxBytes;
        _hasMore = page.hasMore && _tracks.length < _totalCount;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e is StateError ? e.message : '无法加载音乐云盘，请检查网络连接后重试';
      setState(() => _error = msg);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await _loadPage(limit: _pageSize, offset: _tracks.length);
      if (!mounted) return;
      final existingIds = _tracks.map((t) => t.id).toSet();
      final incoming = page.tracks
          .where((t) => !existingIds.contains(t.id))
          .toList(growable: false);
      setState(() {
        _tracks.addAll(incoming);
        if (page.count > 0) _totalCount = page.count;
        if (page.usedBytes > 0) _usedBytes = page.usedBytes;
        if (page.maxBytes > 0) _maxBytes = page.maxBytes;
        _hasMore = page.hasMore && incoming.isNotEmpty;
      });
    } catch (_) {
      _toast('加载更多云盘歌曲失败，请重试');
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _pickAndUpload() async {
    if (_busyTask) return;
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: '选择要上传到音乐云盘的音频文件',
      type: FileType.audio,
      allowMultiple: true,
    );
    final paths = picked?.paths.whereType<String>().toList() ?? const [];
    if (paths.isEmpty || !mounted) return;

    String? customTitle;
    String? customArtist;
    String? customAlbum;

    if (paths.length == 1) {
      final (defTitle, defArtist) = NeteaseApiService.parseAudioFilename(
        paths.first,
      );
      final meta = await showDialog<({String title, String artist, String album})>(
        context: context,
        builder: (_) => _CloudUploadMetaDialog(
          initialTitle: defTitle,
          initialArtist: defArtist,
        ),
      );
      if (meta == null || !mounted) return;
      customTitle = meta.title;
      customArtist = meta.artist;
      customAlbum = meta.album;
    }

    setState(() {
      _busyTask = true;
      _taskProgress = 0;
      _taskStatus = '准备上传 ${paths.length} 首歌曲...';
    });

    int okCount = 0;
    int instantCount = 0;
    String? lastError;

    try {
      for (var i = 0; i < paths.length; i++) {
        final file = File(paths[i]);
        final name = NeteaseApiService.parseAudioFilename(file.path).$1;
        final res = await _uploadSong(
          file,
          songName: paths.length == 1 ? customTitle : null,
          artist: paths.length == 1 ? customArtist : null,
          album: paths.length == 1 ? customAlbum : null,
          onProgress: (p, stage) {
            if (!mounted) return;
            setState(() {
              _taskProgress = (i + p) / paths.length;
              _taskStatus =
                  '正在上传 (${i + 1}/${paths.length})《${paths.length == 1 && (customTitle?.isNotEmpty ?? false) ? customTitle : name}》· $stage';
            });
          },
        );
        if (res.ok) {
          okCount++;
          if (res.instantMatch) instantCount++;
        } else {
          lastError = res.message;
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _busyTask = false;
          _taskStatus = '';
        });
      }
    }

    if (!mounted) return;
    if (okCount == paths.length) {
      final suffix = instantCount > 0 ? '（其中 $instantCount 首触发云端秒传）' : '';
      _toast('上传完成：成功 $okCount 首$suffix');
      await _refresh();
    } else if (okCount > 0) {
      _toast('部分上传成功：$okCount / ${paths.length} 首（${lastError ?? '部分文件失败'}）');
      await _refresh();
    } else {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('上传未完成'),
          content: Text(lastError ?? '上传到音乐云盘失败，请稍后重试'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _downloadTracks(List<MediaItem> songs) async {
    if (_busyTask || songs.isEmpty) return;
    setState(() {
      _busyTask = true;
      _taskProgress = 0;
      _taskStatus = '正在准备下载 ${songs.length} 首云盘歌曲...';
    });

    int okCount = 0;
    String? lastSaved;
    try {
      for (var i = 0; i < songs.length; i++) {
        final song = songs[i];
        if (mounted) {
          setState(() {
            _taskProgress = i / songs.length;
            _taskStatus =
                '正在下载 (${i + 1}/${songs.length})《${song.title}》...';
          });
        }
        try {
          final saved = await _downloadSong(song, subFolder: '音乐云盘');
          if (saved != null) {
            okCount++;
            lastSaved = saved;
          }
        } catch (_) {}
      }
    } finally {
      if (mounted) {
        setState(() {
          _busyTask = false;
          _taskStatus = '';
        });
      }
    }

    if (!mounted) return;
    if (okCount > 0) {
      showMd3eGlassToast(
        context,
        songs.length == 1 && lastSaved != null
            ? '已下载《${songs.first.title}》'
            : '云盘下载完成：成功 $okCount / ${songs.length} 首',
        icon: Icons.download_done_rounded,
        duration: const Duration(seconds: 3),
        actionLabel: '查看下载',
        onAction: () => openDownloadManager(context, initialTab: 0),
      );
    } else {
      showMd3eGlassToast(
        context,
        '下载失败：未能获取云盘音频直链',
        icon: Icons.error_outline_rounded,
      );
    }
  }

  Future<void> _confirmAndDelete(List<MediaItem> targets) async {
    if (_busyTask || targets.isEmpty) return;
    final single = targets.length == 1;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(single ? '从云盘删除歌曲' : '批量删除云盘歌曲'),
        content: Text(
          single
              ? '确定要从网易云音乐云盘中永久删除《${targets.first.title}》吗？删除后无法恢复。'
              : '确定要从网易云音乐云盘中永久删除选中的 ${targets.length} 首歌曲吗？删除后无法恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busyTask = true;
      _taskProgress = 0.5;
      _taskStatus = '正在从云盘删除...';
    });
    final ids = targets.map((t) => t.id).toList(growable: false);
    ({bool ok, String message}) res;
    try {
      res = await _deleteSongs(ids);
    } catch (_) {
      res = (ok: false, message: '删除云盘歌曲失败，请稍后重试');
    } finally {
      if (mounted) {
        setState(() {
          _busyTask = false;
          _taskStatus = '';
        });
      }
    }
    if (!mounted) return;

    if (res.ok) {
      final idSet = ids.toSet();
      setState(() {
        _tracks.removeWhere((t) => idSet.contains(t.id));
        _selectedIds.removeAll(idSet);
        if (_totalCount >= idSet.length) {
          _totalCount -= idSet.length;
        }
      });
      _toast(res.message);
      await _refresh();
    } else {
      _toast(res.message);
    }
  }

  List<MediaItem> get _filteredTracks {
    final q = _filter.text.trim().toLowerCase();
    if (q.isEmpty) return _tracks;
    return _tracks.where((t) {
      final fileName = (t.extras?['fileName'] ?? '').toString().toLowerCase();
      return t.title.toLowerCase().contains(q) ||
          (t.artist ?? '').toLowerCase().contains(q) ||
          (t.album ?? '').toLowerCase().contains(q) ||
          fileName.contains(q);
    }).toList(growable: false);
  }

  void _playAt(List<MediaItem> songs, int index) {
    if (songs.isEmpty || index < 0 || index >= songs.length) return;
    MikazsukiMusicHandler().updateQueue(songs, index: index, queueName: '音乐云盘');
  }

  Widget _buildTrackRow(List<MediaItem> list, int index) {
    final song = list[index];
    final cs = Theme.of(context).colorScheme;
    final pic = song.artUri?.toString() ?? '';
    final selected = _selectedIds.contains(song.id);
    final fileSize = (song.extras?['fileSize'] as num?)?.toInt() ?? 0;
    final bitrate = (song.extras?['bitrate'] as num?)?.toInt() ?? 0;

    void toggleSelect() {
      setState(() {
        if (selected) {
          _selectedIds.remove(song.id);
        } else {
          _selectedIds.add(song.id);
        }
      });
    }

    final leading = _manageMode
        ? Checkbox(value: selected, onChanged: (_) => toggleSelect())
        : (pic.isNotEmpty
              ? CachedImage(
                  imageUrl: pic,
                  width: 44,
                  height: 44,
                  borderRadius: 10,
                  pWidth: 120,
                  pHeight: 120,
                )
              : Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.cloud_done_outlined,
                    size: 20,
                    color: cs.onSecondaryContainer,
                  ),
                ));

    final metaParts = <String>[];
    if ((song.artist ?? '').isNotEmpty) metaParts.add(song.artist!);
    if ((song.album ?? '').isNotEmpty) metaParts.add(song.album!);
    if (bitrate >= 500000) {
      metaParts.add('无损');
    } else if (bitrate > 0) {
      metaParts.add('${(bitrate / 1000).round()}k');
    }
    if (fileSize > 0) {
      metaParts.add(CloudDriveResult.formatBytes(fileSize));
    }

    return SongContextMenuRegion(
      song: song,
      onPlayNow: () => _playAt(list, index),
      child: ListTile(
        leading: leading,
        title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          metaParts.join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: _manageMode
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: '下载到本地',
                    onPressed: _busyTask ? null : () => _downloadTracks([song]),
                    icon: const Icon(Icons.download_outlined, size: 20),
                  ),
                  IconButton(
                    tooltip: '从云盘删除',
                    onPressed: _busyTask
                        ? null
                        : () => _confirmAndDelete([song]),
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  ),
                  SongMoreButton(
                    song: song,
                    onPlayNow: () => _playAt(list, index),
                  ),
                ],
              ),
        onTap: _manageMode ? toggleSelect : () => _playAt(list, index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final filtered = _filteredTracks;
    final selectedSongs = _tracks
        .where((t) => _selectedIds.contains(t.id))
        .toList(growable: false);
    final allFilteredSelected =
        filtered.isNotEmpty &&
        filtered.every((t) => _selectedIds.contains(t.id));

    return Scaffold(
      appBar: AppBar(
        title: const Text('音乐云盘'),
        actions: [
          if (_loggedIn)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Md3eGlassIconButton(
                tooltip: '刷新云盘',
                size: 38,
                iconSize: 19,
                onPressed: (_loading || _busyTask) ? null : _refresh,
                icon: Icons.refresh_rounded,
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: !_loggedIn
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.cloud_off_rounded,
                        size: 56,
                        color: cs.onSurfaceVariant,
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        '登录后可管理与收听网易云音乐云盘',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: () async {
                          await context.push(AppRouter.login);
                          if (mounted && _loggedIn) {
                            _refresh();
                          }
                        },
                        icon: const Icon(Icons.login_rounded, size: 18),
                        label: const Text('前往登录'),
                      ),
                    ],
                  ),
                ),
              )
            : RefreshIndicator(
                onRefresh: _refresh,
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        MediaQuery.sizeOf(context).width < 600 ? 12 : 16,
                        8,
                        MediaQuery.sizeOf(context).width < 600 ? 12 : 16,
                        10,
                      ),
                      child: Card(
                        child: Padding(
                          padding: EdgeInsets.all(
                            MediaQuery.sizeOf(context).width < 600 ? 14 : 16,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _totalCount > 0
                                            ? '共 $_totalCount 首云盘歌曲'
                                            : '我的网易云音乐云盘',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      if (_maxBytes > 0) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          '已用 ${CloudDriveResult.formatBytes(_usedBytes)} / ${CloudDriveResult.formatBytes(_maxBytes)}',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      FilledButton.icon(
                                        onPressed: filtered.isEmpty
                                            ? null
                                            : () => _playAt(filtered, 0),
                                        icon: const Icon(
                                          Icons.play_arrow_rounded,
                                          size: 20,
                                        ),
                                        label: const Text('播放全部'),
                                      ),
                                      FilledButton.tonalIcon(
                                        onPressed: _busyTask
                                            ? null
                                            : _pickAndUpload,
                                        icon: const Icon(
                                          Icons.cloud_upload_outlined,
                                          size: 18,
                                        ),
                                        label: const Text('上传歌曲'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed:
                                            (_tracks.isEmpty || _busyTask)
                                            ? null
                                            : () => setState(() {
                                                _manageMode = !_manageMode;
                                                if (!_manageMode) {
                                                  _selectedIds.clear();
                                                }
                                              }),
                                        icon: Icon(
                                          _manageMode
                                              ? Icons.close_rounded
                                              : Icons.checklist_rounded,
                                          size: 18,
                                        ),
                                        label: Text(
                                          _manageMode ? '退出管理' : '批量管理',
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              if (_maxBytes > 0) ...[
                                const SizedBox(height: 10),
                                Md3eWavyProgressIndicator(
                                  value: (_usedBytes / _maxBytes).clamp(
                                    0.0,
                                    1.0,
                                  ),
                                  height: 9,
                                  animate: false,
                                ),
                              ],
                              if (_busyTask) ...[
                                const SizedBox(height: 12),
                                Md3eWavyProgressIndicator(
                                  value: _taskProgress > 0
                                      ? _taskProgress.clamp(0.0, 1.0)
                                      : null,
                                  height: 10,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _taskStatus,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.primary,
                                  ),
                                ),
                              ],
                              if (_manageMode) ...[
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () {
                                        setState(() {
                                          if (allFilteredSelected) {
                                            for (final t in filtered) {
                                              _selectedIds.remove(t.id);
                                            }
                                          } else {
                                            for (final t in filtered) {
                                              _selectedIds.add(t.id);
                                            }
                                          }
                                        });
                                      },
                                      icon: Icon(
                                        allFilteredSelected
                                            ? Icons.deselect_rounded
                                            : Icons.select_all_rounded,
                                        size: 18,
                                      ),
                                      label: Text(
                                        allFilteredSelected ? '取消全选' : '全选当前',
                                      ),
                                    ),
                                    FilledButton.tonalIcon(
                                      onPressed:
                                          (selectedSongs.isEmpty || _busyTask)
                                          ? null
                                          : () => _downloadTracks(selectedSongs),
                                      icon: const Icon(
                                        Icons.download_rounded,
                                        size: 17,
                                      ),
                                      label: Text(
                                        '下载选中 (${selectedSongs.length})',
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed:
                                          (selectedSongs.isEmpty || _busyTask)
                                          ? null
                                          : () => _confirmAndDelete(
                                              selectedSongs,
                                            ),
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 17,
                                      ),
                                      label: Text(
                                        '删除选中 (${selectedSongs.length})',
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 12),
                              TextField(
                                controller: _filter,
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  hintText: '筛选云盘歌曲、歌手或文件名',
                                  prefixIcon: const Icon(
                                    Icons.search_rounded,
                                    size: 20,
                                  ),
                                  suffixIcon: _filter.text.isNotEmpty
                                      ? IconButton(
                                          onPressed: () {
                                            _filter.clear();
                                            setState(() {});
                                          },
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                          ),
                                        )
                                      : null,
                                  isDense: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (_loading && _tracks.isEmpty)
                      const Expanded(
                        child: Center(child: Md3eMorphingLoader()),
                      )
                    else if (_error != null && _tracks.isEmpty)
                      Expanded(
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _error!,
                                style: TextStyle(color: cs.onSurfaceVariant),
                              ),
                              const SizedBox(height: 12),
                              FilledButton.tonalIcon(
                                onPressed: _refresh,
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('重新加载'),
                              ),
                            ],
                          ),
                        ),
                      )
                    else if (filtered.isEmpty)
                      Expanded(
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            const SizedBox(height: 72),
                            Center(
                              child: Text(
                                _tracks.isEmpty
                                    ? '音乐云盘中还没有歌曲，点击上方「上传歌曲」添加'
                                    : '没有匹配的云盘歌曲',
                                style: TextStyle(color: cs.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Expanded(
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          itemCount: filtered.length + (_hasMore ? 1 : 0),
                          itemBuilder: (_, i) {
                            if (i >= filtered.length) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                child: Center(
                                  child: _loadingMore
                                      ? const SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : OutlinedButton(
                                          onPressed: _loadMore,
                                          child: Text(
                                            '加载更多（已加载 ${_tracks.length} / $_totalCount）',
                                          ),
                                        ),
                                ),
                              );
                            }
                            return _buildTrackRow(filtered, i);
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

class _CloudUploadMetaDialog extends StatefulWidget {
  final String initialTitle;
  final String initialArtist;

  const _CloudUploadMetaDialog({
    required this.initialTitle,
    required this.initialArtist,
  });

  @override
  State<_CloudUploadMetaDialog> createState() => _CloudUploadMetaDialogState();
}

class _CloudUploadMetaDialogState extends State<_CloudUploadMetaDialog> {
  late final TextEditingController _titleCtrl = TextEditingController(
    text: widget.initialTitle,
  );
  late final TextEditingController _artistCtrl = TextEditingController(
    text: widget.initialArtist,
  );
  final TextEditingController _albumCtrl = TextEditingController();

  @override
  void dispose() {
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _albumCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('上传歌曲到音乐云盘'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _titleCtrl,
              decoration: const InputDecoration(
                labelText: '歌曲名',
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _artistCtrl,
              decoration: const InputDecoration(
                labelText: '歌手',
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _albumCtrl,
              decoration: const InputDecoration(
                labelText: '专辑（可选）',
                isDense: true,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            title: _titleCtrl.text.trim(),
            artist: _artistCtrl.text.trim(),
            album: _albumCtrl.text.trim(),
          )),
          child: const Text('开始上传'),
        ),
      ],
    );
  }
}
