import 'package:mikazsukis_playlist/widgets/popular_artists.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../common/mikazsuki_music_handler.dart';
import '../../common/netease_api_service.dart';
import '../../router/app_router.dart';
import '../../utils/time_utils.dart';
import '../../widgets/cache_image.dart';
import '../../widgets/md3e_components.dart';
import '../../widgets/search_bar_with_suggestions.dart';
import '../../widgets/song_context_menu.dart';
import '../catalog.dart';
import '../main/provider.dart';

final catalogSearchProvider = Provider(
  (ref) => NeteaseApiService().searchCatalog,
);

class SearchPage extends ConsumerStatefulWidget {
  final String? initialQuery;
  const SearchPage({super.key, this.initialQuery});
  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _controller = TextEditingController();
  final _history = <String>[];
  final _prefs = SharedPreferences.getInstance();
  late final _historyKey =
      'search.history.${NeteaseApiService().currentUser?.userId ?? 0}';
  SearchKind _kind = SearchKind.song;
  String _query = '';
  bool _remember = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_checkClear);
    _query = widget.initialQuery?.trim() ?? '';
    _controller.text = _query;
    _restoreHistory();
  }

  Future<void> _restoreHistory() async {
    final prefs = await _prefs;
    if (!mounted) return;
    setState(() {
      _remember = prefs.getBool('$_historyKey.enabled') ?? true;
      _history.addAll(prefs.getStringList(_historyKey) ?? []);
      if (_query.isNotEmpty) _saveQuery(_query);
    });
  }

  void _saveQuery(String text) {
    if (!_remember) return;
    _history.removeWhere((s) => s.toLowerCase() == text.toLowerCase());
    _history.insert(0, text);
    if (_history.length > 12) _history.length = 12;
    _persist();
  }

  Future<void> _persist() async {
    final prefs = await _prefs;
    await prefs.setStringList(_historyKey, List.of(_history));
    await prefs.setBool('$_historyKey.enabled', _remember);
  }

  void _checkClear() {
    if (_controller.text.isEmpty && _query.isNotEmpty) {
      setState(() => _query = '');
    }
  }

  @override
  void didUpdateWidget(covariant SearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialQuery != widget.initialQuery &&
        widget.initialQuery != null) {
      final nextQuery = widget.initialQuery!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit(nextQuery);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit(String value) {
    FocusScope.of(context).unfocus();
    final text = value.trim();
    _controller.text = text;
    setState(() {
      _query = text;
      if (text.isNotEmpty) _saveQuery(text);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final compact = MediaQuery.sizeOf(context).width < 600;
    final padding = compact ? 12.0 : 24.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(padding, compact ? 10 : 18, padding, 0),
      child: Column(
        children: [
          Row(
            children: [
              if (!compact) ...[
                Text(
                  '搜索',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 24),
              ],
              Expanded(
                child: SearchBarWithSuggestions(
                  controller: _controller,
                  height: 48,
                  hintText: '歌曲、歌手、专辑或歌单',
                  onSubmit: _submit,
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: '搜索',
                onPressed: () => _submit(_controller.text),
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                if (box.maxHeight < 50) return const SizedBox.shrink();
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Md3eConnectedButtonGroup<SearchKind>(
                          selected: _kind,
                          segments: SearchKind.values
                              .map(
                                (kind) => Md3eSegment<SearchKind>(
                                  value: kind,
                                  label: kind.label,
                                ),
                              )
                              .toList(),
                          onSelected: (kind) {
                            FocusScope.of(context).unfocus();
                            setState(() => _kind = kind);
                            if (_controller.text.trim() != _query) {
                              _submit(_controller.text);
                            }
                          },
                        ),
                      ),
                    ),
                    Expanded(
                      child: _query.isEmpty
                          ? _landing(context)
                          : _Results(
                              key: ValueKey((_query, _kind)),
                              query: _query,
                              kind: _kind,
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _landing(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(
        bottom: 24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '最近搜索',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (_history.isNotEmpty)
              TextButton(
                onPressed: () {
                  final previous = List.of(_history);
                  setState(_history.clear);
                  _persist();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: const Text('已清空最近搜索'),
                      action: SnackBarAction(
                        label: '撤销',
                        onPressed: () {
                          if (!mounted) return;
                          setState(() {
                            for (final text in previous) {
                              if (!_history.contains(text) &&
                                  _history.length < 12) {
                                _history.add(text);
                              }
                            }
                          });
                          _persist();
                        },
                      ),
                    ),
                  );
                },
                child: const Text('清空'),
              ),
            IconButton(
              tooltip: _remember ? '暂停搜索记录' : '开启搜索记录',
              icon: Icon(
                _remember
                    ? Icons.history_rounded
                    : Icons.history_toggle_off_rounded,
              ),
              onPressed: () {
                setState(() {
                  _remember = !_remember;
                });
                _persist();
              },
            ),
          ],
        ),
        if (_history.isEmpty || !_remember)
          Text(
            _remember ? '搜索过的关键词会保存在这台设备上' : '已暂停记录搜索',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        if (_history.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final word in _history)
                InputChip(
                  label: Text(
                    word,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: () => _submit(word),
                  onDeleted: () {
                    setState(() => _history.remove(word));
                    _persist();
                  },
                ),
            ],
          ),
        const SizedBox(height: 24),
        const PopularArtists(expanded: true),
      ],
    );
  }
}

class _Results extends ConsumerStatefulWidget {
  final String query;
  final SearchKind kind;
  const _Results({super.key, required this.query, required this.kind});
  @override
  ConsumerState<_Results> createState() => _ResultsState();
}

class _ResultsState extends ConsumerState<_Results> {
  final songs = <MediaItem>[];
  final artists = <ArtistBrief>[];
  final albums = <AlbumBrief>[];
  final playlists = <PlaylistBrief>[];
  int get count =>
      songs.length + artists.length + albums.length + playlists.length;
  bool loading = false, more = true;
  Object? error;
  int? total;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      const limit = 30;
      final page = await ref.read(catalogSearchProvider)(
        widget.query,
        widget.kind,
        offset: count,
        limit: limit,
      );
      if (!mounted) return;
      songs.addAll(page.songs);
      artists.addAll(page.artists);
      albums.addAll(page.albums);
      playlists.addAll(page.playlists);
      total = page.total ?? total;
      more =
          page.length > 0 &&
          (total == null ? page.length == limit : count < total!);
    } catch (e) {
      error = e;
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final current = songs.isEmpty
        ? null
        : ref.watch(mediaItemProvider).value?.id;
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(
        bottom: 24 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: count + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          if (count == 0) return const SizedBox.shrink();
          return SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${widget.kind.label} · ${total ?? count}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                ),
                if (songs.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => _play(0),
                    icon: const Icon(Icons.play_circle_fill_rounded),
                    label: Text('播放这 ${songs.length} 首'),
                  ),
              ],
            ),
          );
        }
        if (index == count + 1) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: loading
                  ? const CircularProgressIndicator()
                  : error != null
                  ? TextButton.icon(
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(
                        error is CatalogVerificationRequired
                            ? '请登录后重试'
                            : '加载失败，点击重试',
                      ),
                      onPressed: _load,
                    )
                  : count == 0
                  ? Text('没有找到相关${widget.kind.label}，换个关键词试试')
                  : more
                  ? OutlinedButton(onPressed: _load, child: const Text('加载更多'))
                  : const SizedBox.shrink(),
            ),
          );
        }
        final i = index - 1;
        switch (widget.kind) {
          case SearchKind.song:
            final song = songs[i];
            final active = current == song.id;
            return SongContextMenuRegion(
              song: song,
              onPlayNow: () => _play(i),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                selected: active,
                selectedTileColor: cs.secondaryContainer.withAlpha(140),
                leading: _cover(song.artUri?.toString() ?? ''),
                title: _title(song.title),
                subtitle: SongCredits(song, showAlbum: true),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (active) Icon(Icons.equalizer_rounded, color: cs.primary),
                    if (MediaQuery.sizeOf(context).width >= 700)
                      Text(
                        TimeUtils.formatDuration(
                          (song.duration ?? Duration.zero).inSeconds,
                        ),
                      ),
                    SongMoreButton(song: song, onPlayNow: () => _play(i)),
                  ],
                ),
                onTap: () => _play(i),
              ),
            );
          case SearchKind.artist:
            final artist = artists[i];
            return ListTile(
              leading: _cover(artist.picUrl, circle: true),
              title: _title(artist.name),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => openArtistProfile(context, artist),
            );
          case SearchKind.album:
            final album = albums[i];
            return ListTile(
              leading: _cover(album.cover),
              title: _title(album.name),
              subtitle: Text(
                '${album.artist} · ${album.size} 首',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => openAlbum(context, album.id),
            );
          case SearchKind.playlist:
            final list = playlists[i];
            return PlaylistContextMenuRegion(
              playlist: list,
              child: ListTile(
                leading: _cover(list.picUrl),
                title: _title(list.name),
                subtitle: Text(
                  '${list.trackCount} 首 · ${list.creatorName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.push(AppRouter.playlist, extra: list.id),
              ),
            );
        }
      },
    );
  }

  void _play(int index) => MikazsukiMusicHandler().updateQueue(
    songs,
    index: index,
    queueName: 'search-${widget.query}',
  );
  Widget _title(String s) => Text(
    s,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(fontWeight: FontWeight.w600),
  );
  Widget _cover(String url, {bool circle = false}) => CachedImage(
    imageUrl: url,
    width: 48,
    height: 48,
    pWidth: 128,
    pHeight: 128,
    borderRadius: circle ? 24 : 10,
  );
}
