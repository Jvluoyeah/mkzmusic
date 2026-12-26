import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../common/download_manager_service.dart';
import '../../common/mikazsuki_music_handler.dart';
import '../../common/music_storage.dart';
import '../../common/theme_settings.dart';
import '../../widgets/cache_image.dart';
import '../../widgets/md3e_components.dart';

class DownloadManagerPage extends StatefulWidget {
  final int initialTab;

  const DownloadManagerPage({super.key, this.initialTab = 0});

  @override
  State<DownloadManagerPage> createState() => _DownloadManagerPageState();
}

class _DownloadManagerPageState extends State<DownloadManagerPage> {
  final _manager = DownloadManagerService();
  final _searchCtrl = TextEditingController();
  late int _tab = widget.initialTab.clamp(0, 1);
  String _folderLabel = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _manager.init();
    await _manager.refresh();
    final label = await _manager.currentFolderDisplay();
    if (mounted) {
      setState(() => _folderLabel = label);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _formatDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _pickDownloadFolder() async {
    await MusicStorage.pick();
    await _load();
    if (mounted) {
      showMd3eGlassToast(
        context,
        '下载目录已更新：$_folderLabel',
        icon: Icons.folder_rounded,
      );
    }
  }

  Future<void> _playTracks(List<DownloadTask> tasks, int startIndex) async {
    if (tasks.isEmpty) return;
    final items = tasks.map((t) => t.toMediaItem()).toList();
    await MikazsukiMusicHandler().updateQueue(
      items,
      index: startIndex.clamp(0, items.length - 1),
      queueName: '下载管理',
    );
  }

  Future<void> _confirmDelete(DownloadTask task) async {
    var deleteLocalFile = !task.exportedToSafTree;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('移除已下载歌曲'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('确定移除《${task.title}》？'),
              if (!task.exportedToSafTree) ...[
                const SizedBox(height: 10),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: deleteLocalFile,
                  onChanged: (v) =>
                      setDialogState(() => deleteLocalFile = v ?? true),
                  title: const Text('同时删除本地音频与歌词文件'),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确认移除'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    await _manager.deleteCompleted(task, deleteFile: deleteLocalFile);
    if (mounted) {
      showMd3eGlassToast(
        context,
        deleteLocalFile ? '已删除《${task.title}》及本地文件' : '已从下载列表移除《${task.title}》',
        icon: Icons.delete_outline_rounded,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

    return Scaffold(
      appBar: AppBar(
        title: const Text('下载管理'),
        actions: [
          if (isDesktop)
            TextButton.icon(
              onPressed: () => _manager.openDownloadFolder(),
              icon: const Icon(Icons.folder_open_rounded, size: 18),
              label: const Text('打开目录'),
            )
          else
            TextButton.icon(
              onPressed: _pickDownloadFolder,
              icon: const Icon(Icons.folder_open_rounded, size: 18),
              label: const Text('下载目录'),
            ),
          IconButton(
            tooltip: '重新扫描下载目录',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: ListenableBuilder(
        listenable: _manager,
        builder: (context, _) {
          final completed = _manager.completedTasks;
          final active = _manager.activeTasks;
          final query = _searchCtrl.text.trim().toLowerCase();
          final filtered = query.isEmpty
              ? completed
              : completed.where((t) {
                  return t.title.toLowerCase().contains(query) ||
                      t.artist.toLowerCase().contains(query) ||
                      t.album.toLowerCase().contains(query);
                }).toList();

          return LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 720;
              final pad = wide ? 24.0 : 16.0;
              final bottomClearance = wide ? 124.0 : 160.0;

              return SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(pad, 8, pad, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _TabPill(
                                label: '已下载单曲',
                                count: completed.length,
                                selected: _tab == 0,
                                onTap: () => setState(() => _tab = 0),
                              ),
                              const SizedBox(width: 10),
                              _TabPill(
                                label: '正在下载',
                                count: active.length,
                                selected: _tab == 1,
                                highlightCount: _manager.runningCount > 0,
                                onTap: () => setState(() => _tab = 1),
                              ),
                              const Spacer(),
                              if (wide && _folderLabel.isNotEmpty)
                                Flexible(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(999),
                                    onTap: _pickDownloadFolder,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.drive_folder_upload_rounded,
                                            size: 16,
                                            color: cs.onSurfaceVariant,
                                          ),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              _folderLabel,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color: cs.onSurfaceVariant,
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          if (_tab == 0)
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                FilledButton.icon(
                                  onPressed: filtered.isEmpty
                                      ? null
                                      : () => _playTracks(filtered, 0),
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text('播放全部'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _pickDownloadFolder,
                                  icon: const Icon(
                                    Icons.create_new_folder_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('更改目录'),
                                ),
                                SizedBox(
                                  width: wide ? 240 : box.maxWidth - pad * 2,
                                  height: 40,
                                  child: TextField(
                                    controller: _searchCtrl,
                                    onChanged: (_) => setState(() {}),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      hintText: '搜索已下载歌曲或歌手',
                                      prefixIcon: const Icon(
                                        Icons.search_rounded,
                                        size: 18,
                                      ),
                                      suffixIcon: _searchCtrl.text.isEmpty
                                          ? null
                                          : IconButton(
                                              icon: const Icon(
                                                Icons.close_rounded,
                                                size: 16,
                                              ),
                                              onPressed: () {
                                                _searchCtrl.clear();
                                                setState(() {});
                                              },
                                            ),
                                      filled: true,
                                      fillColor: cs.surfaceContainerHigh,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(999),
                                        borderSide: BorderSide.none,
                                      ),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 8,
                                          ),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          else if (active.any((t) => !t.isRunning))
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: _manager.clearInactiveTasks,
                                icon: const Icon(
                                  Icons.cleaning_services_outlined,
                                  size: 17,
                                ),
                                label: const Text('清除失败与已取消记录'),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_manager.isScanning)
                      const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: LinearProgressIndicator(minHeight: 2),
                      )
                    else
                      const SizedBox(height: 12),
                    Expanded(
                      child: _tab == 0
                          ? _buildCompletedList(
                              context,
                              filtered,
                              wide: wide,
                              pad: pad,
                              bottomClearance: bottomClearance,
                              isDesktop: isDesktop,
                            )
                          : _buildActiveList(
                              context,
                              active,
                              pad: pad,
                              bottomClearance: bottomClearance,
                            ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildCompletedList(
    BuildContext context,
    List<DownloadTask> items, {
    required bool wide,
    required double pad,
    required double bottomClearance,
    required bool isDesktop,
  }) {
    final cs = Theme.of(context).colorScheme;
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(pad, 24, pad, bottomClearance),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.download_done_rounded,
                size: 46,
                color: cs.onSurfaceVariant.withAlpha(140),
              ),
              const SizedBox(height: 12),
              Text(
                _searchCtrl.text.trim().isEmpty
                    ? '还没有已下载的歌曲'
                    : '未找到匹配的已下载歌曲',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '在歌曲菜单、歌单或播放页点击下载，完成后会自动收录到这里',
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        if (wide)
          Padding(
            padding: EdgeInsets.fromLTRB(pad + 10, 4, pad + 10, 8),
            child: DefaultTextStyle(
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: cs.onSurfaceVariant,
              ),
              child: const Row(
                children: [
                  SizedBox(width: 34, child: Text('#')),
                  Expanded(flex: 5, child: Text('标题')),
                  Expanded(flex: 3, child: Text('专辑')),
                  SizedBox(width: 96, child: Text('下载时间')),
                  SizedBox(width: 76, child: Text('大小')),
                  SizedBox(width: 84),
                ],
              ),
            ),
          ),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(pad, 0, pad, bottomClearance),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final task = items[index];
              final badge = task.formatBadge;
              final sizeText = DownloadManagerService.formatBytes(
                task.totalBytes,
              );
              final dateText = _formatDate(task.completedAt ?? task.createdAt);

              return Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _playTracks(items, index),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: wide
                        ? Row(
                            children: [
                              SizedBox(
                                width: 34,
                                child: Text(
                                  (index + 1).toString().padLeft(2, '0'),
                                  style: TextStyle(
                                    color: cs.onSurfaceVariant,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 5,
                                child: Row(
                                  children: [
                                    _TrackCover(artUri: task.artUri),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  task.title,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 14,
                                                  ),
                                                ),
                                              ),
                                              if (badge.isNotEmpty) ...[
                                                const SizedBox(width: 6),
                                                _QualityTag(badge),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            task.artist.isEmpty
                                                ? '本地下载'
                                                : task.artist,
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
                                  ],
                                ),
                              ),
                              Expanded(
                                flex: 3,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 12),
                                  child: Text(
                                    task.album.isEmpty ? '—' : task.album,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 96,
                                child: Text(
                                  dateText,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: cs.onSurfaceVariant,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 76,
                                child: Text(
                                  sizeText.isEmpty ? '—' : sizeText,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: cs.onSurfaceVariant,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 84,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    if (isDesktop && task.savedPath != null)
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: '在文件夹中显示',
                                        onPressed: () =>
                                            _manager.openDownloadFolder(
                                              task.savedPath,
                                            ),
                                        icon: const Icon(
                                          Icons.folder_open_rounded,
                                          size: 18,
                                        ),
                                      ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: '删除',
                                      onPressed: () => _confirmDelete(task),
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 18,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              _TrackCover(artUri: task.artUri),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            task.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                        if (badge.isNotEmpty) ...[
                                          const SizedBox(width: 6),
                                          _QualityTag(badge),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      [
                                        if (task.artist.isNotEmpty) task.artist,
                                        if (sizeText.isNotEmpty) sizeText,
                                        dateText,
                                      ].join(' · '),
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
                              IconButton(
                                tooltip: '删除',
                                onPressed: () => _confirmDelete(task),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 20,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildActiveList(
    BuildContext context,
    List<DownloadTask> tasks, {
    required double pad,
    required double bottomClearance,
  }) {
    final cs = Theme.of(context).colorScheme;
    if (tasks.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(pad, 24, pad, bottomClearance),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.downloading_rounded,
                size: 46,
                color: cs.onSurfaceVariant.withAlpha(140),
              ),
              const SizedBox(height: 12),
              Text(
                '暂无正在下载的任务',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '在歌曲菜单或播放页点击下载后，可在此实时查看进度或取消任务',
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: EdgeInsets.fromLTRB(pad, 0, pad, bottomClearance),
      itemCount: tasks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final task = tasks[index];
        final progress = task.progress;
        final percentText = progress != null
            ? '${(progress * 100).round()}%'
            : (task.status == DownloadTaskStatus.queued ? '等待中' : '下载中');
        final bytesText = task.totalBytes > 0
            ? '${DownloadManagerService.formatBytes(task.receivedBytes)} / ${DownloadManagerService.formatBytes(task.totalBytes)}'
            : DownloadManagerService.formatBytes(task.receivedBytes);

        final subtitle = switch (task.status) {
          DownloadTaskStatus.queued => '正在获取音频地址...',
          DownloadTaskStatus.downloading =>
            bytesText.isEmpty ? percentText : '$percentText · $bytesText',
          DownloadTaskStatus.failed => task.errorMessage ?? '下载失败',
          DownloadTaskStatus.cancelled => '已取消下载',
          DownloadTaskStatus.completed => '下载完成',
        };

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cs.outlineVariant.withAlpha(110)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  _TrackCover(artUri: task.artUri),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          task.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [
                            if (task.artist.isNotEmpty) task.artist,
                            subtitle,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: task.status == DownloadTaskStatus.failed
                                ? cs.error
                                : cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (task.isRunning)
                    IconButton(
                      tooltip: '取消下载',
                      onPressed: () => _manager.cancelTask(task.id),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    )
                  else ...[
                    IconButton(
                      tooltip: '重新下载',
                      onPressed: () => _manager.retryTask(task.id),
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                    ),
                    IconButton(
                      tooltip: '移除记录',
                      onPressed: () => _manager.removeActiveTask(task.id),
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    ),
                  ],
                ],
              ),
              if (task.isRunning) ...[
                const SizedBox(height: 10),
                Md3eWavyProgressIndicator(
                  value: progress,
                  height: 8,
                  animate: true,
                  color: cs.safePrimaryFill,
                  trackColor: cs.onSurface.withAlpha(32),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _TabPill extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final bool highlightCount;
  final VoidCallback onTap;

  const _TabPill({
    required this.label,
    required this.count,
    required this.selected,
    this.highlightCount = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = selected ? cs.primaryContainer : cs.surfaceContainerHigh;
    final fg = selected ? cs.onPrimaryContainer : cs.onSurfaceVariant;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: fg,
                ),
              ),
              if (count > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: highlightCount
                        ? cs.safePrimaryFill
                        : fg.withAlpha(32),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: highlightCount
                          ? contrastingInk(cs.safePrimaryFill)
                          : fg,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TrackCover extends StatelessWidget {
  final String artUri;
  const _TrackCover({required this.artUri});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (artUri.isEmpty) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          Icons.music_note_rounded,
          size: 20,
          color: cs.onSurfaceVariant,
        ),
      );
    }
    return CachedImage(
      imageUrl: artUri,
      width: 44,
      height: 44,
      borderRadius: 10,
      pWidth: 120,
      pHeight: 120,
    );
  }
}

class _QualityTag extends StatelessWidget {
  final String label;
  const _QualityTag(this.label);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withAlpha(180),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: cs.onPrimaryContainer,
        ),
      ),
    );
  }
}
