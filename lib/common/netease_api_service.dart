import 'package:audio_service/audio_service.dart';
import 'package:bujuan_music/widgets/cache_image.dart';
import 'package:bujuan_music/widgets/lyric/mode/lyric_line.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NeteaseUser {
  final int userId;
  final String nickname;
  final String avatarUrl;
  final String signature;
  final int vipType;

  const NeteaseUser({
    required this.userId,
    required this.nickname,
    required this.avatarUrl,
    this.signature = '',
    this.vipType = 0,
  });

  factory NeteaseUser.fromJson(Map<String, dynamic> json) {
    return NeteaseUser(
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      nickname: (json['nickname'] ?? '网易云用户').toString(),
      avatarUrl: normalizeMusicImageUrl((json['avatarUrl'] ?? '').toString()),
      signature: (json['signature'] ?? '').toString(),
      vipType: (json['vipType'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'nickname': nickname,
        'avatarUrl': avatarUrl,
        'signature': signature,
        'vipType': vipType,
      };
}

class PlaylistBrief {
  final int id;
  final String name;
  final String picUrl;
  final int trackCount;
  final int playCount;
  final String creatorName;
  final String description;

  const PlaylistBrief({
    required this.id,
    required this.name,
    required this.picUrl,
    this.trackCount = 0,
    this.playCount = 0,
    this.creatorName = '',
    this.description = '',
  });

  factory PlaylistBrief.fromJson(Map<String, dynamic> json) {
    final creator = json['creator'] as Map<String, dynamic>?;
    final rawPic = (json['picUrl'] ?? json['coverImgUrl'] ?? '').toString();
    return PlaylistBrief(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] ?? '').toString(),
      picUrl: normalizeMusicImageUrl(rawPic),
      trackCount: (json['trackCount'] as num?)?.toInt() ?? 0,
      playCount:
          (json['playCount'] as num?)?.toInt() ??
          (json['playcount'] as num?)?.toInt() ??
          0,
      creatorName: (creator?['nickname'] ?? '').toString(),
      description: (json['description'] ?? json['copywriter'] ?? '').toString(),
    );
  }
}

class ArtistBrief {
  final int id;
  final String name;
  final String picUrl;

  const ArtistBrief({
    required this.id,
    required this.name,
    required this.picUrl,
  });

  factory ArtistBrief.fromJson(Map<String, dynamic> json) {
    final rawPic = (json['img1v1Url'] ?? json['picUrl'] ?? '').toString();
    return ArtistBrief(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] ?? '').toString(),
      picUrl: normalizeMusicImageUrl(rawPic),
    );
  }
}

class PlaylistDetailInfo {
  final PlaylistBrief playlist;
  final List<MediaItem> tracks;

  const PlaylistDetailInfo({
    required this.playlist,
    required this.tracks,
  });
}

class QrCheckResult {
  final int code;
  final String message;
  final String cookie;

  const QrCheckResult({
    required this.code,
    required this.message,
    this.cookie = '',
  });
}

/// Client for NeteaseCloudMusicApiEnhanced/api-enhanced REST service.
/// Docs: https://github.com/NeteaseCloudMusicApiEnhanced/api-enhanced
class NeteaseApiService {
  NeteaseApiService._internal();
  static final NeteaseApiService _instance = NeteaseApiService._internal();
  factory NeteaseApiService() => _instance;

  static const String defaultBaseUrl = 'http://127.0.0.1:3000';
  static const String _prefBaseUrlKey = 'api_enhanced_base_url';
  static const String _prefCookieKey = 'manual_cookie';
  static const String _prefAudioLevelKey = 'api_enhanced_audio_level';

  String _baseUrl = defaultBaseUrl;
  String _cookie = '';
  String _audioLevel = 'exhigh';
  NeteaseUser? _currentUser;

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      headers: kNeteaseMediaHeaders,
      validateStatus: (status) => status != null && status < 500,
    ),
  );

  String get baseUrl => _baseUrl;
  String get cookie => _cookie;
  String get audioLevel => _audioLevel;
  NeteaseUser? get currentUser => _currentUser;
  bool get hasCookie => _cookie.trim().isNotEmpty;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _baseUrl = _normalizeBaseUrl(prefs.getString(_prefBaseUrlKey) ?? defaultBaseUrl);
    _cookie = prefs.getString(_prefCookieKey) ?? '';
    _audioLevel = prefs.getString(_prefAudioLevelKey) ?? 'exhigh';
  }

  String _normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return defaultBaseUrl;
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Future<void> setBaseUrl(String url) async {
    _baseUrl = _normalizeBaseUrl(url);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefBaseUrlKey, _baseUrl);
  }

  Future<void> setAudioLevel(String level) async {
    _audioLevel = level;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefAudioLevelKey, level);
  }

  Future<void> setCookie(String cookie) async {
    _cookie = cookie.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefCookieKey, _cookie);
  }

  Future<void> clearSession() async {
    _cookie = '';
    _currentUser = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefCookieKey);
  }

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, dynamic>? params,
    bool withTimestamp = false,
    bool includeCookie = true,
  }) async {
    final query = <String, dynamic>{...?params};
    if (withTimestamp) {
      query['timestamp'] = DateTime.now().millisecondsSinceEpoch;
    }
    if (includeCookie && _cookie.isNotEmpty) {
      query['cookie'] = _cookie;
    }
    final response = await _dio.get('$_baseUrl$path', queryParameters: query);
    if (response.data is Map<String, dynamic>) {
      return response.data as Map<String, dynamic>;
    }
    if (response.data is Map) {
      return Map<String, dynamic>.from(response.data as Map);
    }
    throw Exception('Invalid response from $_baseUrl$path');
  }

  Future<(bool, String)> testConnection([String? candidateUrl]) async {
    final url = candidateUrl == null ? _baseUrl : _normalizeBaseUrl(candidateUrl);
    try {
      final response = await _dio.get(
        '$url/login/status',
        queryParameters: {'timestamp': DateTime.now().millisecondsSinceEpoch},
      );
      if (response.statusCode == 200) {
        return (true, '连接成功 ($url)');
      }
      return (false, '服务返回 HTTP ${response.statusCode}');
    } catch (e) {
      return (false, '无法连接到 $url ($e)');
    }
  }

  // ==================== Auth ====================

  Future<String?> getQrKey() async {
    final data = await _get('/login/qr/key', withTimestamp: true, includeCookie: false);
    final inner = data['data'] as Map<String, dynamic>?;
    return inner?['unikey']?.toString();
  }

  Future<String?> createQrUrl(String key) async {
    final data = await _get(
      '/login/qr/create',
      params: {'key': key, 'qrimg': 'true'},
      withTimestamp: true,
      includeCookie: false,
    );
    final inner = data['data'] as Map<String, dynamic>?;
    return inner?['qrurl']?.toString();
  }

  Future<QrCheckResult> checkQr(String key) async {
    final data = await _get(
      '/login/qr/check',
      params: {'key': key},
      withTimestamp: true,
      includeCookie: false,
    );
    return QrCheckResult(
      code: (data['code'] as num?)?.toInt() ?? 0,
      message: (data['message'] ?? '').toString(),
      cookie: (data['cookie'] ?? '').toString(),
    );
  }

  Future<(bool, String)> sendCaptcha(String phone) async {
    final data = await _get(
      '/captcha/sent',
      params: {'phone': phone},
      withTimestamp: true,
      includeCookie: false,
    );
    final code = (data['code'] as num?)?.toInt() ?? 0;
    if (code == 200) {
      return (true, '验证码已发送');
    }
    return (false, (data['message'] ?? data['msg'] ?? '发送失败 ($code)').toString());
  }

  Future<(bool, String)> loginCellphone({
    required String phone,
    required String captcha,
  }) async {
    final data = await _get(
      '/login/cellphone',
      params: {'phone': phone, 'captcha': captcha},
      withTimestamp: true,
      includeCookie: false,
    );
    final code = (data['code'] as num?)?.toInt() ?? 0;
    if (code == 200) {
      final cookieStr = (data['cookie'] ?? '').toString();
      if (cookieStr.isNotEmpty) {
        await setCookie(cookieStr);
      }
      final profile = data['profile'] as Map<String, dynamic>?;
      if (profile != null) {
        _currentUser = NeteaseUser.fromJson(profile);
      }
      return (true, '登录成功');
    }
    return (false, (data['message'] ?? data['msg'] ?? '登录失败 ($code)').toString());
  }

  Future<NeteaseUser?> fetchUserAccount() async {
    try {
      final data = await _get('/login/status', withTimestamp: true);
      final inner = data['data'] as Map<String, dynamic>?;
      final profile = inner?['profile'] as Map<String, dynamic>?;
      if (profile != null && profile['userId'] != null) {
        _currentUser = NeteaseUser.fromJson(profile);
        return _currentUser;
      }
      final acc = await _get('/user/account', withTimestamp: true);
      final accProfile = acc['profile'] as Map<String, dynamic>?;
      if (accProfile != null && accProfile['userId'] != null) {
        _currentUser = NeteaseUser.fromJson(accProfile);
        return _currentUser;
      }
    } catch (e) {
      debugPrint('fetchUserAccount error: $e');
    }
    return null;
  }

  // ==================== Discovery & Playlists ====================

  Future<List<PlaylistBrief>> recommendPlaylists() async {
    if (hasCookie) {
      try {
        final data = await _get('/recommend/resource', withTimestamp: true);
        final list = data['recommend'] as List?;
        if (list != null && list.isNotEmpty) {
          return list
              .whereType<Map>()
              .map((e) => PlaylistBrief.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        }
      } catch (e) {
        debugPrint('recommendResource fallback to personalized: $e');
      }
    }
    final data = await _get('/personalized', params: {'limit': 12});
    final list = data['result'] as List? ?? [];
    return list
        .whereType<Map>()
        .map((e) => PlaylistBrief.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<MediaItem>> recommendSongs() async {
    if (hasCookie) {
      try {
        final data = await _get('/recommend/songs', withTimestamp: true);
        final inner = data['data'] as Map<String, dynamic>?;
        final list = inner?['dailySongs'] as List?;
        if (list != null && list.isNotEmpty) {
          return list
              .whereType<Map>()
              .map((e) => _songToMediaItem(Map<String, dynamic>.from(e)))
              .toList();
        }
      } catch (e) {
        debugPrint('recommendSongs fallback to personalized/newsong: $e');
      }
    }
    return personalizedNewSongs(limit: 20);
  }

  Future<List<MediaItem>> personalizedNewSongs({int limit = 20}) async {
    final data = await _get('/personalized/newsong', params: {'limit': limit});
    final list = data['result'] as List? ?? [];
    return list.whereType<Map>().map((raw) {
      final map = Map<String, dynamic>.from(raw);
      final song = map['song'] as Map?;
      final artists = (song?['artists'] as List? ?? [])
          .whereType<Map>()
          .map((a) => (a['name'] ?? '').toString())
          .where((n) => n.isNotEmpty)
          .join(' / ');
      final album = song?['album'] as Map?;
      final pic = normalizeMusicImageUrl(
        (map['picUrl'] ?? album?['picUrl'] ?? '').toString(),
      );
      final durationMs = (song?['duration'] as num?)?.toInt() ?? 0;
      return MediaItem(
        id: '${map['id']}',
        title: (map['name'] ?? '').toString(),
        artist: artists,
        album: (album?['name'] ?? '').toString(),
        duration: Duration(milliseconds: durationMs),
        artUri: pic.isEmpty ? null : Uri.tryParse(pic),
        extras: {'mv': (song?['mvid'] as num?)?.toInt() ?? 0},
      );
    }).toList();
  }

  Future<List<ArtistBrief>> topArtists({int limit = 15}) async {
    final data = await _get('/top/artists', params: {'limit': limit});
    final list = data['artists'] as List? ?? [];
    return list
        .whereType<Map>()
        .map((e) => ArtistBrief.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<PlaylistDetailInfo> playlistDetail(int id) async {
    final data = await _get('/playlist/detail', params: {'id': id});
    final pl = data['playlist'] as Map<String, dynamic>? ?? {};
    final brief = PlaylistBrief.fromJson(pl);

    final trackIds = (pl['trackIds'] as List? ?? [])
        .whereType<Map>()
        .map((e) => (e['id'] as num?)?.toInt() ?? 0)
        .where((tid) => tid > 0)
        .toList();

    List<MediaItem> tracks = [];
    if (trackIds.isNotEmpty) {
      final batch = trackIds.take(200).join(',');
      final detailData = await _get('/song/detail', params: {'ids': batch});
      final songs = detailData['songs'] as List? ?? [];
      tracks = songs
          .whereType<Map>()
          .map((e) => _songToMediaItem(Map<String, dynamic>.from(e)))
          .toList();
    } else {
      final inlineTracks = pl['tracks'] as List? ?? [];
      tracks = inlineTracks
          .whereType<Map>()
          .map((e) => _songToMediaItem(Map<String, dynamic>.from(e)))
          .toList();
    }

    return PlaylistDetailInfo(playlist: brief, tracks: tracks);
  }

  Future<List<PlaylistBrief>> userPlaylists(int uid) async {
    final data = await _get(
      '/user/playlist',
      params: {'uid': uid, 'limit': 100},
      withTimestamp: true,
    );
    final list = data['playlist'] as List? ?? [];
    return list
        .whereType<Map>()
        .map((e) => PlaylistBrief.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  // ==================== Search, URL & Lyric ====================

  Future<List<MediaItem>> searchSongs(String keywords, {int limit = 30}) async {
    final trimmed = keywords.trim();
    if (trimmed.isEmpty) return const [];
    final data = await _get(
      '/cloudsearch',
      params: {'keywords': trimmed, 'type': 1, 'limit': limit},
    );
    final result = data['result'] as Map<String, dynamic>?;
    final songs = result?['songs'] as List? ?? [];
    return songs
        .whereType<Map>()
        .map((e) => _songToMediaItem(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<String> songUrl(String songId, {String? level}) async {
    final targetLevel = level ?? _audioLevel;
    final url = await _fetchSongUrlV1(songId, targetLevel);
    if (url.isNotEmpty) return url;
    if (targetLevel != 'standard') {
      final fallback = await _fetchSongUrlV1(songId, 'standard');
      if (fallback.isNotEmpty) return fallback;
    }
    return '';
  }

  Future<String> _fetchSongUrlV1(String songId, String level) async {
    try {
      final data = await _get(
        '/song/url/v1',
        params: {'id': songId, 'level': level},
        withTimestamp: true,
      );
      final list = data['data'] as List?;
      if (list != null && list.isNotEmpty && list.first is Map) {
        final rawUrl = (list.first['url'] ?? '').toString().trim();
        if (rawUrl.isNotEmpty) {
          return rawUrl.startsWith('http://')
              ? 'https://${rawUrl.substring(7)}'
              : rawUrl;
        }
      }
    } catch (e) {
      debugPrint('songUrl($songId, $level) error: $e');
    }
    return '';
  }

  Future<List<LyricLine>> songLyric(String songId) async {
    if (songId.isEmpty) return const [];
    try {
      final data = await _get('/lyric', params: {'id': songId});
      final lrc = (data['lrc'] as Map?)?['lyric']?.toString() ?? '';
      return parseLrc(lrc);
    } catch (e) {
      debugPrint('songLyric error: $e');
      return const [];
    }
  }

  Future<bool> likeSong(String songId, {bool like = true}) async {
    try {
      final data = await _get(
        '/like',
        params: {'id': songId, 'like': like},
        withTimestamp: true,
      );
      return (data['code'] as num?)?.toInt() == 200;
    } catch (_) {
      return false;
    }
  }

  MediaItem _songToMediaItem(Map<String, dynamic> e) {
    final artists = (e['ar'] as List? ?? e['artists'] as List? ?? [])
        .whereType<Map>()
        .map((a) => (a['name'] ?? '').toString())
        .where((n) => n.isNotEmpty)
        .join(' / ');
    final album = (e['al'] ?? e['album']) as Map?;
    final pic = normalizeMusicImageUrl((album?['picUrl'] ?? '').toString());
    final durationMs =
        (e['dt'] as num?)?.toInt() ?? (e['duration'] as num?)?.toInt() ?? 0;
    return MediaItem(
      id: '${e['id']}',
      title: (e['name'] ?? '').toString(),
      artist: artists,
      album: (album?['name'] ?? '').toString(),
      duration: Duration(milliseconds: durationMs),
      artUri: pic.isEmpty ? null : Uri.tryParse(pic),
      extras: {'mv': (e['mv'] as num?)?.toInt() ?? 0},
    );
  }

  static List<LyricLine> parseLrc(String lrc) {
    if (lrc.isEmpty) return const [];
    final regex = RegExp(r'\[(\d+):(\d+(?:\.\d+)?)\](.*)');
    final result = <LyricLine>[];
    for (final line in lrc.split('\n')) {
      final match = regex.firstMatch(line);
      if (match != null) {
        final min = int.tryParse(match.group(1) ?? '0') ?? 0;
        final sec = double.tryParse(match.group(2) ?? '0') ?? 0;
        final text = (match.group(3) ?? '').trim();
        if (text.isNotEmpty) {
          result.add(
            LyricLine(
              text: text,
              timestamp: Duration(
                minutes: min,
                milliseconds: (sec * 1000).round(),
              ),
            ),
          );
        }
      }
    }
    result.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return result;
  }
}
