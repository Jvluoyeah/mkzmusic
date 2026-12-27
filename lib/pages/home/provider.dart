import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/common/lyric_line.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final RegExp _kLyricCreditPattern = RegExp(
  r'^(?:作词|作曲|编曲|词曲|词|曲|制作人?|监制|混音|母带|录音|配唱|和声|合声|和音|吉他|贝斯|鼓|键盘|钢琴|弦乐|提琴|人声|演唱|歌手|统筹|企划|出品|发行|宣发|封面|视觉|调教|调校|OP|SP|Lyricist|Lyrics|Composer|Arranger|Producer|Vocal|Vocalist|Mixed|Mastered|Guitar|Bass|Drums?|Piano|Strings|Chorus)\s*[:：\-/]',
  caseSensitive: false,
);
final RegExp _kGenericLabelPattern = RegExp(r'^[^:：]{1,10}\s*[:：]\s*\S+');
final RegExp _kPunctuationOnlyPattern = RegExp(
  r'^[\s\p{P}\p{S}~♪♫♬・·\-_=+]+$',
  unicode: true,
);
final RegExp _kBracketOnlyPattern = RegExp(
  r'^(?:\[[^\]]*\]|\([^)]*\)|（[^）]*）|【[^】]*】)$',
);

/// Picks a random, readable lyric line from [lines], filtering out credits,
/// instrumental placeholders, and bare punctuation.
String? pickRandomHeroLyricLine(
  List<LyricLine> lines, {
  math.Random? random,
}) {
  if (lines.isEmpty) return null;
  final candidates = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final cleaned = lines[i].text
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.runes.length < 4) continue;
    if (_kPunctuationOnlyPattern.hasMatch(cleaned)) continue;
    if (_kBracketOnlyPattern.hasMatch(cleaned)) continue;
    if (cleaned.contains('纯音乐') ||
        cleaned.contains('请欣赏') ||
        cleaned.contains('暂无歌词') ||
        cleaned.contains('无歌词')) {
      continue;
    }
    if (_kLyricCreditPattern.hasMatch(cleaned) ||
        _kGenericLabelPattern.hasMatch(cleaned)) {
      continue;
    }
    if (i == 0 && (cleaned.contains(' - ') || cleaned.contains(' — '))) {
      continue;
    }
    candidates.add(cleaned);
  }
  if (candidates.isEmpty) return null;
  final readable = candidates
      .where((line) => line.runes.length <= 46)
      .toList(growable: false);
  final pool = readable.isNotEmpty ? readable : candidates;
  final rng = random ?? math.Random();
  return pool[rng.nextInt(pool.length)];
}

enum HomeRefresh { radar, playlists, all }

class HomeData {
  final HomeRefresh? refreshing;
  final List<PlaylistBrief> radarPlaylists;
  final List<PlaylistBrief> playlists;
  final List<MediaItem> dailySongs;
  final List<MediaItem> newSongs;
  final String radarDayKey;
  final int radarCoverRevision;

  const HomeData({
    this.refreshing,
    required this.radarPlaylists,
    required this.playlists,
    required this.dailySongs,
    required this.newSongs,
    this.radarDayKey = '',
    this.radarCoverRevision = 0,
  });

  static String todayKey([DateTime? now]) {
    final d = now ?? DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  String get heroCover => dailySongs.isNotEmpty
      ? (dailySongs.first.artUri?.toString() ?? '')
      : (radarPlaylists.isNotEmpty
            ? radarPlaylists.first.picUrl
            : (playlists.isNotEmpty ? playlists.first.picUrl : ''));
}

final popularArtistsProvider = FutureProvider<List<ArtistBrief>>((ref) {
  return NeteaseApiService().topArtists(limit: 24);
});

final homeApiProvider = Provider((ref) => NeteaseApiService());
final newAlbumProvider = AsyncNotifierProvider<HomeFeed, HomeData>(
  HomeFeed.new,
);

class HomeFeed extends AsyncNotifier<HomeData> {
  late _PlaylistDeck _deck;

  @override
  Future<HomeData> build() async {
    final api = ref.watch(homeApiProvider);
    final deck = _deck = _PlaylistDeck(api);
    final data = await _load(api);
    if (data.playlists.isNotEmpty) {
      deck.remember(data.playlists);
      return data;
    }
    if (!ref.mounted || deck != _deck) return data;
    try {
      return HomeData(
        radarPlaylists: data.radarPlaylists,
        playlists: await deck.next(data.radarPlaylists),
        dailySongs: data.dailySongs,
        newSongs: data.newSongs,
        radarDayKey: data.radarDayKey,
        radarCoverRevision: data.radarCoverRevision,
      );
    } catch (_) {
      return data;
    }
  }

  Future<HomeData> _load(NeteaseApiService api) async {
    final (radars, rec, daily, newest) = await (
      api.radarPlaylists(),
      api.recommendPlaylists(),
      api.recommendSongs(),
      api.personalizedNewSongs(limit: 20),
    ).wait;
    final ids = <int>{};
    List<PlaylistBrief> unique(List<PlaylistBrief> items) => items
        .where((p) => p.id > 0 && p.name.trim().isNotEmpty && ids.add(p.id))
        .toList();
    return HomeData(
      radarPlaylists: unique(radars),
      playlists: unique(rec),
      dailySongs: daily,
      newSongs: newest,
      radarDayKey: HomeData.todayKey(),
      radarCoverRevision: 0,
    );
  }

  Future<String?> refresh(HomeRefresh part) async {
    final old = state.asData?.value;
    if (old == null || old.refreshing != null) return null;
    final deck = _deck;
    final api = ref.read(homeApiProvider);
    state = AsyncData(
      HomeData(
        refreshing: part,
        radarPlaylists: old.radarPlaylists,
        playlists: old.playlists,
        dailySongs: old.dailySongs,
        newSongs: old.newSongs,
        radarDayKey: old.radarDayKey,
        radarCoverRevision: old.radarCoverRevision,
      ),
    );
    try {
      final fresh = part == HomeRefresh.all ? await _load(api) : null;
      final radar =
          fresh?.radarPlaylists ??
          (part == HomeRefresh.radar
              ? await api.radarPlaylists()
              : old.radarPlaylists);
      if (!ref.mounted || deck != _deck) return null;
      final actual = radar.isEmpty ? old.radarPlaylists : radar;
      final radarIds = actual.map((p) => p.id).toSet();
      final next = part == HomeRefresh.radar
          ? const <PlaylistBrief>[]
          : await deck.next(actual, personal: fresh?.playlists ?? const []);
      if (!ref.mounted || deck != _deck) return null;
      state = AsyncData(
        HomeData(
          radarPlaylists: actual,
          playlists: next.isEmpty
              ? old.playlists.where((p) => !radarIds.contains(p.id)).toList()
              : next,
          dailySongs: fresh != null && fresh.dailySongs.isNotEmpty
              ? fresh.dailySongs
              : old.dailySongs,
          newSongs: fresh != null && fresh.newSongs.isNotEmpty
              ? fresh.newSongs
              : old.newSongs,
          radarDayKey: part != HomeRefresh.playlists
              ? HomeData.todayKey()
              : old.radarDayKey,
          radarCoverRevision: part != HomeRefresh.playlists
              ? old.radarCoverRevision + 1
              : old.radarCoverRevision,
        ),
      );
      if (part == HomeRefresh.radar) {
        if (radar.isEmpty) return '暂时没能刷新雷达，请稍后重试';
        if (actual.length == old.radarPlaylists.length &&
            old.radarPlaylists.every((p) => radarIds.contains(p.id))) {
          return '暂无新雷达，打开歌单可查看最新曲目';
        }
      } else if (next.isEmpty) {
        return '暂时没有更多歌单，稍后再试试';
      }
      return null;
    } catch (_) {
      if (!ref.mounted || deck != _deck) return null;
      state = AsyncData(old);
      return '刷新失败，请稍后再试';
    }
  }
}

class _PlaylistDeck {
  _PlaylistDeck(this.api);
  final NeteaseApiService api;
  final _seen = <int>{};
  final _pool = <PlaylistBrief>[];
  final _categories = ['日语', '华语', '电子', 'ACG', '摇滚', '欧美', '轻音乐']..shuffle();
  int _page = 0;

  void remember(List<PlaylistBrief> items) {
    _seen.addAll(items.map((p) => p.id));
    while (_seen.length > 300) {
      _seen.remove(_seen.first);
    }
  }

  Future<List<PlaylistBrief>> next(
    List<PlaylistBrief> radar, {
    List<PlaylistBrief> personal = const [],
  }) async {
    const size = 8;
    final excluded = {..._seen, ...radar.map((p) => p.id)};
    bool accept(PlaylistBrief p) =>
        p.id > 0 && p.name.trim().isNotEmpty && excluded.add(p.id);
    final candidates = [...personal.where(accept), ..._pool.where(accept)];
    final categories = ['全部', ..._categories];
    for (var attempt = 0; attempt < 3 && candidates.length < size; attempt++) {
      try {
        final page = await api.discoverPlaylists(
          offset: (_page ~/ categories.length) * 30,
          category: categories[_page % categories.length],
        );
        _page++;
        candidates.addAll(page.where(accept).toList()..shuffle());
      } catch (_) {
        if (candidates.isEmpty) rethrow;
        break;
      }
    }
    _pool
      ..clear()
      ..addAll(candidates.skip(size));
    final batch = candidates.take(size).toList();
    remember(batch);
    return batch;
  }
}
