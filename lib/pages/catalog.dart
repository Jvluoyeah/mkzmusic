import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import '../common/netease_api_service.dart';
import '../common/mikazsuki_music_handler.dart';
import '../widgets/cache_image.dart';
import '../widgets/md3e_components.dart';
import '../widgets/song_context_menu.dart';

void openAlbum(BuildContext context, int id) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => _AlbumPage(id)));
}

Future<void> openArtist(BuildContext context, MediaItem song) async {
  if (song.id.startsWith('file:')) return;
  var artists = songArtists(song);
  if (artists.isEmpty) {
    try {
      final tracks = await NeteaseApiService().songDetailsByIds([song.id]);
      if (tracks.isNotEmpty) artists = songArtists(tracks.first);
    } catch (_) {}
  }
  if (!context.mounted) return;
  if (artists.isEmpty) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('暂时无法获取歌手信息')));
    return;
  }
  final artist = artists.length == 1
      ? artists.first
      : await showMd3eGlassBottomSheet<ArtistBrief>(
          context: context,
          showDragHandle: true,
          scrollBuilder: (ctx, scrollController) => SafeArea(
            child: ListView(
              controller: scrollController,
              shrinkWrap: true,
              children: [
                for (final a in artists)
                  ListTile(
                    leading: const Icon(Icons.person_outline_rounded),
                    title: Text(a.name),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.pop(ctx, a),
                  ),
              ],
            ),
          ),
        );
  if (context.mounted && artist != null) {
    openArtistProfile(context, artist);
  }
}

void openArtistProfile(BuildContext context, ArtistBrief artist) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => _ArtistPage(artist)),
  );
}

class _ArtistPage extends StatefulWidget {
  final ArtistBrief artist;
  const _ArtistPage(this.artist);
  @override
  State<_ArtistPage> createState() => _ArtistState();
}

class _ArtistState extends State<_ArtistPage> {
  ArtistBrief get artist => widget.artist;
  late final profile = NeteaseApiService().artistProfile(artist.id);
  @override
  Widget build(BuildContext context) {
    final api = NeteaseApiService();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: FutureBuilder(
            future: profile,
            builder: (context, snapshot) {
              final detail = snapshot.data ?? artist;
              return Row(
                children: [
                  if (detail.picUrl.isNotEmpty) ...[
                    CachedImage(
                      imageUrl: detail.picUrl,
                      width: 38,
                      height: 38,
                      borderRadius: 19,
                      pWidth: 100,
                      pHeight: 100,
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(artist.name, overflow: TextOverflow.ellipsis),
                  ),
                  if (detail.bio.isNotEmpty)
                    TextButton.icon(
                      icon: const Icon(Icons.info_outline_rounded),
                      label: const Text('简介'),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => AlertDialog(
                          title: Text(artist.name),
                          scrollable: true,
                          content: Text(detail.bio),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          bottom: const TabBar(
            tabs: [
              Tab(text: '歌曲'),
              Tab(text: '专辑'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _PagedList<MediaItem>(
              load: (offset) async {
                final result = await api.artistSongs(artist.id, offset);
                return (result.songs, result.more);
              },
              row: (songs, i) => trackTile(songs, i, artist.name),
            ),
            _PagedList<AlbumBrief>(
              load: (offset) async {
                final result = await api.artistAlbums(artist.id, offset);
                return (result.albums, result.more);
              },
              row: (albums, i) {
                final a = albums[i];
                return ListTile(
                  leading: _cover(a.cover),
                  title: Text(a.name),
                  subtitle: Text('${a.size} 首歌曲'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => openAlbum(context, a.id),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

Widget _cover(String url) => url.isEmpty
    ? const SizedBox.square(dimension: 48, child: Icon(Icons.album_outlined))
    : CachedImage(
        imageUrl: url,
        width: 48,
        height: 48,
        pWidth: 120,
        pHeight: 120,
      );

Widget trackTile(List<MediaItem> songs, int i, String name) {
  final song = songs[i];
  void play() =>
      MikazsukiMusicHandler().updateQueue(songs, index: i, queueName: name);
  return SongContextMenuRegion(
    song: song,
    onPlayNow: play,
    child: ListTile(
      leading: _cover(song.artUri?.toString() ?? ''),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: SongCredits(song, showAlbum: true),
      trailing: SongMoreButton(song: song, onPlayNow: play),
      onTap: play,
    ),
  );
}

class _AlbumPage extends StatefulWidget {
  final int id;
  const _AlbumPage(this.id);
  @override
  State<_AlbumPage> createState() => _AlbumState();
}

class _AlbumState extends State<_AlbumPage> {
  late var request = NeteaseApiService().albumDetails(widget.id);
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: request,
    builder: (context, snapshot) {
      final data = snapshot.data;
      return Scaffold(
        appBar: AppBar(title: Text(data?.album.name ?? '专辑')),
        body: snapshot.hasError
            ? Center(
                child: _retry(
                  snapshot.error,
                  () => setState(
                    () => request = NeteaseApiService().albumDetails(widget.id),
                  ),
                ),
              )
            : data == null
            ? const Center(child: CircularProgressIndicator())
            : ListView.builder(
                itemCount: data.songs.length + 1,
                itemBuilder: (context, i) {
                  if (i > 0) {
                    return trackTile(data.songs, i - 1, data.album.name);
                  }
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        CachedImage(
                          imageUrl: data.album.cover,
                          width: 156,
                          height: 156,
                          borderRadius: 16,
                        ),
                        const SizedBox(height: 12),
                        Text('${data.album.artist} · ${data.songs.length} 首歌曲'),
                        const SizedBox(height: 12),
                        if (data.songs.isNotEmpty)
                          FilledButton.icon(
                            onPressed: () =>
                                MikazsukiMusicHandler().updateQueue(
                                  data.songs,
                                  queueName: data.album.name,
                                ),
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('播放全部'),
                          ),
                      ],
                    ),
                  );
                },
              ),
      );
    },
  );
}

Widget _retry(Object? error, VoidCallback retry) => TextButton.icon(
  onPressed: retry,
  icon: const Icon(Icons.refresh_rounded),
  label: Text(
    error is CatalogVerificationRequired ? '网易云需要验证，请登录后重试' : '加载失败，点击重试',
  ),
);

class _PagedList<T> extends StatefulWidget {
  final Future<(List<T>, bool)> Function(int) load;
  final Widget Function(List<T>, int) row;
  const _PagedList({required this.load, required this.row});
  @override
  State<_PagedList<T>> createState() => _PagedState<T>();
}

class _PagedState<T> extends State<_PagedList<T>>
    with AutomaticKeepAliveClientMixin {
  final items = <T>[];
  bool busy = false, more = true;
  Object? error;
  @override
  bool get wantKeepAlive => true;
  @override
  void initState() {
    super.initState();
    fetch();
  }

  Future<void> fetch() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final (page, next) = await widget.load(items.length);
      items.addAll(page);
      more = next && page.isNotEmpty;
    } catch (e) {
      error = e;
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView.builder(
      itemCount: items.length + 1,
      itemBuilder: (_, i) {
        if (i < items.length) return widget.row(items, i);
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: busy
                ? const CircularProgressIndicator()
                : error != null
                ? _retry(error, fetch)
                : more
                ? OutlinedButton(onPressed: fetch, child: const Text('加载更多'))
                : Text(items.isEmpty ? '暂无作品' : '已显示全部作品'),
          ),
        );
      },
    );
  }
}

class SongCredits extends StatelessWidget {
  final MediaItem song;
  final bool showAlbum;
  final TextStyle? style;
  const SongCredits(this.song, {super.key, this.showAlbum = false, this.style});

  @override
  Widget build(BuildContext context) {
    final local = song.id.startsWith('file:');
    final albumId = song.extras?['albumId'] as int? ?? 0;
    final artist = song.artist ?? '';
    final album = song.album ?? '';
    Widget link(String text, String tooltip, VoidCallback? open) {
      final label = Text(
        text,
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
      return Flexible(
        child: open == null
            ? label
            : Tooltip(
                message: tooltip,
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: open,
                  child: label,
                ),
              ),
      );
    }

    return Row(
      children: [
        if (artist.isNotEmpty)
          link(artist, '查看歌手', local ? null : () => openArtist(context, song)),
        if (showAlbum && album.isNotEmpty) ...[
          if (artist.isNotEmpty) Text(' · ', style: style),
          link(
            album,
            '查看专辑',
            albumId > 0 ? () => openAlbum(context, albumId) : null,
          ),
        ],
      ],
    );
  }
}
