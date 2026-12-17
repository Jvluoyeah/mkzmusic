import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../common/mikazsuki_music_handler.dart';
import '../../common/netease_api_service.dart';
import '../../router/app_router.dart';
import '../catalog.dart';

typedef CloudDriveLoader =
    Future<CloudDriveResult> Function({int limit, int offset});

class CloudDrivePage extends StatefulWidget {
  final CloudDriveLoader? loader;
  final bool? isLoggedInOverride;

  const CloudDrivePage({
    super.key,
    this.loader,
    this.isLoggedInOverride,
  });

  @override
  State<CloudDrivePage> createState() => _CloudDrivePageState();
}

class _CloudDrivePageState extends State<CloudDrivePage> {
  static const int _pageSize = 50;

  final TextEditingController _filter = TextEditingController();
  final List<MediaItem> _tracks = [];

  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _totalCount = 0;
  int _usedBytes = 0;
  int _maxBytes = 0;
  String? _error;

  bool get _loggedIn =>
      widget.isLoggedInOverride ?? NeteaseApiService().hasCookie;

  CloudDriveLoader get _loadPage =>
      widget.loader ?? NeteaseApiService().getUserCloud;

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

  Future<void> _refresh() async {
    if (_loading) return;
    if (!_loggedIn) {
      setState(() {
        _tracks.clear();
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
        _totalCount = page.count > 0 ? page.count : _tracks.length;
        _usedBytes = page.usedBytes;
        _maxBytes = page.maxBytes;
        _hasMore = page.hasMore && _tracks.length < _totalCount;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e is StateError
          ? e.message
          : '无法加载音乐云盘，请检查网络连接后重试';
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
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('加载更多云盘歌曲失败，请重试'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _loadingMore = false);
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

  void _playAll(List<MediaItem> songs) {
    if (songs.isEmpty) return;
    MikazsukiMusicHandler().updateQueue(songs, index: 0, queueName: '音乐云盘');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final filtered = _filteredTracks;

    return Scaffold(
      appBar: AppBar(
        title: const Text('音乐云盘'),
        actions: [
          if (_loggedIn)
            IconButton(
              tooltip: '刷新云盘',
              onPressed: _loading ? null : _refresh,
              icon: const Icon(Icons.refresh_rounded),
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
                        '登录后可访问账号内的网易云音乐云盘',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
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
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 12,
                                runSpacing: 8,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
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
                                  FilledButton.icon(
                                    onPressed: filtered.isEmpty
                                        ? null
                                        : () => _playAll(filtered),
                                    icon: const Icon(
                                      Icons.play_arrow_rounded,
                                      size: 20,
                                    ),
                                    label: const Text('播放全部'),
                                  ),
                                ],
                              ),
                              if (_maxBytes > 0) ...[
                                const SizedBox(height: 10),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: LinearProgressIndicator(
                                    value: (_usedBytes / _maxBytes).clamp(
                                      0.0,
                                      1.0,
                                    ),
                                    minHeight: 6,
                                  ),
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
                        child: Center(child: CircularProgressIndicator()),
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
                                    ? '音乐云盘中还没有歌曲'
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
                            return trackTile(filtered, i, '音乐云盘');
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
