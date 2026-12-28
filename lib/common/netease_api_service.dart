import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:charset/charset.dart' show gbk, utf16, Utf16Decoder;
import 'package:crypto/crypto.dart';
import 'package:mikazsukis_playlist/common/lyric_line.dart';
import 'package:mikazsukis_playlist/common/netease_crypto.dart';
import 'package:mikazsukis_playlist/common/netease_network.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

part 'listen_friends.dart';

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
      playCount: (json['playCount'] as num?)?.toInt() ??
          (json['playcount'] as num?)?.toInt() ??
          0,
      creatorName: (creator?['nickname'] ?? '').toString(),
      description: (json['description'] ?? json['copywriter'] ?? '').toString(),
    );
  }
}

class CatalogVerificationRequired implements Exception {
  const CatalogVerificationRequired();
}

class AlbumBrief {
  final int id;
  final String name, cover, artist;
  final int size;
  AlbumBrief.fromJson(Map json)
    : id = (json['id'] as num?)?.toInt() ?? 0,
      name = (json['name'] ?? '').toString(),
      cover = normalizeMusicImageUrl((json['picUrl'] ?? '').toString()),
      artist = (json['artist'] is Map
              ? (json['artist']['name'] ?? '')
              : '')
          .toString(),
      size = (json['size'] as num?)?.toInt() ?? 0;
}

List<ArtistBrief> songArtists(MediaItem song) =>
    (jsonDecode(song.extras?['credits'] ?? '[]') as List)
        .map((a) => ArtistBrief.fromJson(a))
        .where((a) => a.id > 0)
        .toList();

class ArtistBrief {
  final int id;
  final String name;
  final String picUrl;

  final String bio;
  const ArtistBrief({
    this.bio = "",
    required this.id,
    required this.name,
    required this.picUrl,
  });

  factory ArtistBrief.fromJson(Map<String, dynamic> json) {
    final rawPic = (json['img1v1Url'] ?? json['picUrl'] ?? '').toString();
    return ArtistBrief(
      bio: json["briefDesc"] ?? "",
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

class CloudDriveResult {
  final List<MediaItem> tracks;
  final int count;
  final int usedBytes;
  final int maxBytes;
  final bool hasMore;

  const CloudDriveResult({
    this.tracks = const [],
    this.count = 0,
    this.usedBytes = 0,
    this.maxBytes = 0,
    this.hasMore = false,
  });

  double get usageRatio =>
      maxBytes > 0 ? (usedBytes / maxBytes).clamp(0.0, 1.0) : 0.0;

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const gb = 1024 * 1024 * 1024;
    const mb = 1024 * 1024;
    if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(2)} GB';
    if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  static int _parseInt(Object? raw) {
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim()) ?? 0;
    return 0;
  }

  factory CloudDriveResult.fromJson(Map<String, dynamic> data) {
    final rawList = data['data'] as List? ?? const [];
    final tracks = rawList
        .whereType<Map>()
        .map((e) => NeteaseApiService.cloudSongFromJson(
              Map<String, dynamic>.from(e),
            ))
        .where((m) => m.id.isNotEmpty && m.id != '0')
        .toList(growable: false);
    return CloudDriveResult(
      tracks: tracks,
      count: _parseInt(data['count']),
      usedBytes: _parseInt(data['size']),
      maxBytes: _parseInt(data['maxSize']),
      hasMore: data['hasMore'] == true,
    );
  }
}

class CloudUploadResult {
  final bool ok;
  final String songId;
  final bool instantMatch;
  final String message;

  const CloudUploadResult({
    required this.ok,
    this.songId = '',
    this.instantMatch = false,
    required this.message,
  });
}

enum PlayLinkFailure {
  network,
  service,
  login,
  unavailable,
  unsupported,
  sessionChanged,
}

class SongPlayInfo {
  final PlayLinkFailure? failure;

  final String url;
  final String level;
  final String type;
  final int br;
  final int size;

  const SongPlayInfo({
    required this.url,
    this.failure,
    this.level = '',
    this.type = '',
    this.br = 0,
    this.size = 0,
  });

  String get formattedSize {
    if (size <= 0) return '';
    final mb = size / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    return '${(size / 1024).toStringAsFixed(0)} KB';
  }

  String get qualityBadge {
    final ext = type.toUpperCase();
    final kbps = br > 0 ? '${(br / 1000).round()}k' : '';
    final label = switch (level) {
      'jymaster' => '超清母带',
      'sky' => '沉浸环绕',
      'jyeffect' => '高清环绕',
      'hires' => 'Hi-Res',
      'lossless' => '无损',
      'exhigh' => '极高',
      'higher' => '较高',
      'standard' => '标准',
      _ => ext.isNotEmpty ? ext : '标准',
    };
    if (ext.isNotEmpty && kbps.isNotEmpty) {
      return '$label · $ext $kbps';
    }
    return label;
  }
}

enum SearchKind {
  song(1, '歌曲'),
  artist(100, '歌手'),
  album(10, '专辑'),
  playlist(1000, '歌单');

  const SearchKind(this.code, this.label);
  final int code;
  final String label;
}

class SearchResults {
  final List<MediaItem> songs;
  final List<ArtistBrief> artists;
  final List<AlbumBrief> albums;
  final List<PlaylistBrief> playlists;
  final int? total;

  const SearchResults({
    this.songs = const [],
    this.artists = const [],
    this.albums = const [],
    this.playlists = const [],
    this.total,
  });

  int get length =>
      songs.length + artists.length + albums.length + playlists.length;

  factory SearchResults.fromJson(SearchKind kind, Map result) {
    final raw = result['${kind.name}s'] as List? ?? const [];
    final count = (result['${kind.name}Count'] as num?)?.toInt();
    final rows = raw.whereType<Map>().map(
      (row) => Map<String, dynamic>.from(row),
    );
    return switch (kind) {
      SearchKind.song => SearchResults(
        total: count,
        songs: rows.map(NeteaseApiService.songFromJson).toList(),
      ),
      SearchKind.artist => SearchResults(
        total: count,
        artists: rows.map(ArtistBrief.fromJson).toList(),
      ),
      SearchKind.album => SearchResults(
        total: count,
        albums: rows.map(AlbumBrief.fromJson).toList(),
      ),
      SearchKind.playlist => SearchResults(
        total: count,
        playlists: rows.map(PlaylistBrief.fromJson).toList(),
      ),
    };
  }
}

class SearchSuggestResult {
  final List<String> keywords;
  final List<MediaItem> songs;
  final List<String> artists;

  const SearchSuggestResult({
    this.keywords = const [],
    this.songs = const [],
    this.artists = const [],
  });

  bool get isEmpty => keywords.isEmpty && songs.isEmpty && artists.isEmpty;
}

class SongComment {
  final int commentId;
  final String content;
  final String userName;
  final String userAvatar;
  final int likedCount;
  final String timeStr;
  final bool isHot;

  const SongComment({
    required this.commentId,
    required this.content,
    required this.userName,
    required this.userAvatar,
    required this.likedCount,
    required this.timeStr,
    this.isHot = false,
  });

  factory SongComment.fromJson(Map<String, dynamic> json, {bool isHot = false}) {
    final user = json['user'] as Map? ?? {};
    final ts = (json['time'] as num?)?.toInt() ?? 0;
    String formattedTime = (json['timeStr'] ?? '').toString();
    if (formattedTime.isEmpty && ts > 0) {
      final dt = DateTime.fromMillisecondsSinceEpoch(ts);
      formattedTime =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    }
    return SongComment(
      commentId: (json['commentId'] as num?)?.toInt() ?? 0,
      content: (json['content'] ?? '').toString(),
      userName: (user['nickname'] ?? '网易云用户').toString(),
      userAvatar: normalizeMusicImageUrl((user['avatarUrl'] ?? '').toString()),
      likedCount: (json['likedCount'] as num?)?.toInt() ?? 0,
      timeStr: formattedTime,
      isHot: isHot,
    );
  }
}

class IncomingListenInvite {
  final String roomId;
  final String inviterId;
  final String inviterName;
  final String inviterAvatar;
  final String message;
  final DateTime time;

  final bool multi;

  const IncomingListenInvite({
    this.multi = false,
    required this.roomId,
    required this.inviterId,
    required this.inviterName,
    required this.inviterAvatar,
    required this.message,
    required this.time,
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

/// Built-in NeteaseCloudMusicApiEnhanced (api-enhanced) client in pure Dart.
/// Works out-of-the-box with zero external server setup (direct weapi/eapi),
/// and optionally supports connecting to an external api-enhanced server.
class NeteaseApiService {
  NeteaseApiService._internal();
  static final NeteaseApiService _instance = NeteaseApiService._internal();
  factory NeteaseApiService() => _instance;

  static const String defaultBaseUrl = 'http://127.0.0.1:3000';
  static const String _prefUseExternalKey = 'api_enhanced_use_external';
  static const String _prefBaseUrlKey = 'api_enhanced_base_url';
  static const String _prefCookieKey = 'manual_cookie';
  static const String _prefAnonCookieKey = 'api_enhanced_anon_cookie';
  static const String _prefDeviceIdKey = 'api_enhanced_device_id';
  static const String _prefAudioLevelKey = 'api_enhanced_audio_level';
  static const String _prefScrobbleKey = 'netease_scrobble_enabled';

  static const String _musicHost = 'https://music.163.com';
  static const String _interfaceHost = 'https://interface.music.163.com';
  static const String _clientLogHost = 'https://clientlog.music.163.com';

  bool _useExternalServer = false;
  String _baseUrl = defaultBaseUrl;
  String _cookie = '';
  String _anonCookie = '';
  String _deviceId = '';
  String _audioLevel = 'exhigh';
  static const _cellularKey = 'audio_cellular_quality';
  String _cellularLevel = '';
  String get cellularLevel => _cellularLevel;

  Future<void> setCellularLevel(String level) async {
    _cellularLevel = level;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cellularKey, level);
  }

  String playbackLevel(bool cellular) =>
      cellular && _cellularLevel.isNotEmpty ? _cellularLevel : _audioLevel;

  static bool cellularTransport(List<ConnectivityResult> networks) =>
      networks.contains(ConnectivityResult.mobile) &&
      !networks.contains(ConnectivityResult.wifi) &&
      !networks.contains(ConnectivityResult.ethernet);

  Future<bool> onCellular() async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    try {
      final networks = await Connectivity().checkConnectivity().timeout(
        const Duration(milliseconds: 800),
      );
      return cellularTransport(networks);
    } catch (_) {
      return false;
    }
  }

  bool _scrobbleEnabled = true;
  NeteaseUser? _currentUser;

  final Random _random = Random();
  late final String _ntesNuid = NeteaseCrypto.randomHex(32);
  late final String _wnmcid = _generateWnmcid();
  String _nmtid = '';

  String _generateWnmcid() {
    const chars = 'abcdefghijklmnopqrstuvwxyz';
    final prefix = List.generate(
      6,
      (_) => chars[_random.nextInt(chars.length)],
    ).join();
    return '$prefix.${DateTime.now().millisecondsSinceEpoch}.01.0';
  }

  final Dio _dio = _buildResilientDio();

  static Dio _buildResilientDio() {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 18),
        headers: kNeteaseMediaHeaders,
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    dio.interceptors.add(
      InterceptorsWrapper(
        onError: (DioException err, ErrorInterceptorHandler handler) async {
          final method = err.requestOptions.method.toUpperCase();
          final noRetry = err.requestOptions.extra['noRetry'] == true;
          final isConnectFailure =
              err.type == DioExceptionType.connectionTimeout ||
              err.type == DioExceptionType.connectionError;
          final isTimeoutAfterSend =
              err.type == DioExceptionType.receiveTimeout ||
              err.type == DioExceptionType.sendTimeout;
          final canRetry =
              !noRetry &&
              (isConnectFailure || (isTimeoutAfterSend && method == 'GET'));
          final attempt = (err.requestOptions.extra['retryAttempt'] as int?) ?? 0;
          if (canRetry && attempt < 2) {
            err.requestOptions.extra['retryAttempt'] = attempt + 1;
            await Future.delayed(Duration(milliseconds: 300 * (attempt + 1)));
            try {
              final response = await dio.fetch<dynamic>(err.requestOptions);
              return handler.resolve(response);
            } catch (_) {}
          }
          return handler.next(err);
        },
      ),
    );
    return dio;
  }

  bool get useExternalServer => _useExternalServer;
  String get baseUrl => _baseUrl;
  String get cookie => _cookie;
  String get audioLevel => _audioLevel;
  bool get scrobbleEnabled => _scrobbleEnabled;
  NeteaseUser? get currentUser => _currentUser;
  bool get hasCookie => _cookie.contains('MUSIC_U=');

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _useExternalServer = prefs.getBool(_prefUseExternalKey) ?? false;
    _baseUrl =
        _normalizeBaseUrl(prefs.getString(_prefBaseUrlKey) ?? defaultBaseUrl);
    _cookie = prefs.getString(_prefCookieKey) ?? '';
    _anonCookie = prefs.getString(_prefAnonCookieKey) ?? '';
    _deviceId = prefs.getString(_prefDeviceIdKey) ?? '';
    if (_deviceId.isEmpty) {
      _deviceId = NeteaseCrypto.randomHex(32).toUpperCase();
      await prefs.setString(_prefDeviceIdKey, _deviceId);
    }
    _cellularLevel = prefs.getString(_cellularKey) ?? '';
    _audioLevel = prefs.getString(_prefAudioLevelKey) ?? 'exhigh';
    audioLevelNotifier.value = _audioLevel;
    _scrobbleEnabled = prefs.getBool(_prefScrobbleKey) ?? true;

    if (!_useExternalServer && !hasCookie && _anonCookie.isEmpty) {
      await _ensureAnonymousCookie();
    }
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

  Future<void> setUseExternalServer(bool value) async {
    _useExternalServer = value;
    _playInfoCache.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefUseExternalKey, value);
    if (!value && !hasCookie && _anonCookie.isEmpty) {
      await _ensureAnonymousCookie();
    }
  }

  Future<void> setBaseUrl(String url) async {
    _baseUrl = _normalizeBaseUrl(url);
    _playInfoCache.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefBaseUrlKey, _baseUrl);
  }

  final ValueNotifier<String> audioLevelNotifier = ValueNotifier<String>(
    'exhigh',
  );

  Future<void> setAudioLevel(String level) async {
    _audioLevel = level;
    audioLevelNotifier.value = level;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefAudioLevelKey, level);
  }

  Future<void> setScrobbleEnabled(bool value) async {
    _scrobbleEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefScrobbleKey, value);
  }

  final sessionRevision = ValueNotifier<int>(0);
  void _resetInbox() {
    _inboxRequest = null;
    _inboxAge = null;
    sessionRevision.value++;
  }

  Future<void> setCookie(String cookie) async {
    _cookie = cookie.trim();
    _currentUser = null;
    _playInfoCache.clear();
    _resetInbox();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefCookieKey, _cookie);
  }

  Future<void> clearSession() async {
    _cookie = '';
    _currentUser = null;
    _playInfoCache.clear();
    _resetInbox();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefCookieKey);
    if (!_useExternalServer && _anonCookie.isEmpty) {
      await _ensureAnonymousCookie();
    }
  }

  // ==================== Built-in api-enhanced Transport ====================

  Map<String, String> _parseCookieMap(String rawCookie) {
    final map = <String, String>{};
    for (final part in rawCookie.split(';')) {
      final idx = part.indexOf('=');
      if (idx > 0) {
        final key = part.substring(0, idx).trim();
        final val = part.substring(idx + 1).trim();
        if (key.isNotEmpty) {
          map[key] = val;
        }
      }
    }
    return map;
  }

  String _activeCookieString({bool includeUserCookie = true}) {
    if (_nmtid.isEmpty) {
      _nmtid = '00O${NeteaseCrypto.randomHex(19)}';
    }
    final map = <String, String>{
      '__remember_me': 'true',
      'ntes_kaola_ad': '1',
      '_ntes_nuid': _ntesNuid,
      '_ntes_nnid': '$_ntesNuid,${DateTime.now().millisecondsSinceEpoch}',
      'WNMCID': _wnmcid,
      'WEVNSM': '1.0.0',
      'osver': 'Microsoft-Windows-10-Professional-build-19045-64bit',
      'os': 'pc',
      'appver': '3.1.17.204416',
      'channel': 'netease',
      'deviceId': _deviceId,
      'NMTID': _nmtid,
    };
    if (includeUserCookie && _cookie.isNotEmpty) {
      map.addAll(_parseCookieMap(_cookie));
    } else if (_anonCookie.isNotEmpty) {
      map.addAll(_parseCookieMap(_anonCookie));
    }
    return map.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  String _extractSetCookies(Headers headers) {
    final raw = headers.map['set-cookie'];
    if (raw == null || raw.isEmpty) return '';
    final pairs = <String, String>{};
    for (final line in raw) {
      final first = line.split(';').first.trim();
      final idx = first.indexOf('=');
      if (idx > 0) {
        final k = first.substring(0, idx).trim();
        final v = first.substring(idx + 1).trim();
        if (k.isNotEmpty && v.isNotEmpty) {
          pairs[k] = v;
          if (k == 'NMTID') {
            _nmtid = v;
          }
        }
      }
    }
    return pairs.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  Map<String, dynamic> _decodeJsonResponse(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    return {};
  }

  Future<void>? _anonymousRequest;

  Future<void> _ensureAnonymousCookie() {
    final pending = _anonymousRequest ??= _registerAnonymous().whenComplete(() {
      _anonymousRequest = null;
    });
    // A slow registration may finish in the background. Do not block startup
    // or another playback request on repeated attempts to create a guest.
    return pending.timeout(const Duration(seconds: 3), onTimeout: () {});
  }

  Future<void> _registerAnonymous() async {
    try {
      final username = NeteaseCrypto.encodeAnonimousUsername(_deviceId);
      final (_, setCookie) = await _postWeapi(
        '/weapi/register/anonimous',
        {'username': username},
        includeUserCookie: false,
      );
      if (setCookie.isNotEmpty) {
        _anonCookie = setCookie;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_prefAnonCookieKey, _anonCookie);
      }
    } catch (e) {
      debugPrint('Anonymous session unavailable: ${e.runtimeType}');
    }
  }

  Future<(Map<String, dynamic>, String)> _postWeapi(
    String path,
    Map<String, dynamic> data, {
    bool includeUserCookie = true,
    String? checkToken,
  }) async {
    final cookieStr = _activeCookieString(includeUserCookie: includeUserCookie);
    final cookieMap = _parseCookieMap(cookieStr);
    final csrf = cookieMap['__csrf'] ?? '';
    final payload = <String, dynamic>{...data, 'csrf_token': csrf};
    final encrypted = NeteaseCrypto.weapi(payload);

    final url =
        '$_musicHost$path${csrf.isNotEmpty ? '?csrf_token=$csrf' : ''}';
    final response = await _dio.post(
      url,
      data: encrypted,
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.plain,
        headers: {
          ...kNeteaseMediaHeaders,
          'Cookie': cookieStr,
          'Origin': _musicHost,
          if (checkToken != null && checkToken.isNotEmpty)
            'X-antiCheatToken': checkToken,
        },
      ),
    );
    return (_decodeJsonResponse(response.data), _extractSetCookies(response.headers));
  }

  /// Fetches a fresh NetEase Yidun anti-cheat checkToken (same as api-enhanced register_checktoken_v3).
  Future<String> fetchCheckTokenV3() async {
    try {
      final response = await _dio.get(
        'https://ac.dun.163yun.com/v3/b?pn=YD00000558929251',
        options: Options(
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 10),
        ),
      );
      final body = response.data?.toString() ?? '';
      final match = RegExp(r'null\(\[(\d+),\d+,"([^"]+)"\]\)').firstMatch(body);
      if (match != null && match.group(1) == '200') {
        return match.group(2) ?? '';
      }
    } catch (e) {
      debugPrint('fetchCheckTokenV3 error: $e');
    }
    return '';
  }

  Future<(Map<String, dynamic>, String)> _postEapi(
    String apiPath,
    Map<String, dynamic> data, {
    bool includeUserCookie = true,
    String? checkToken,
    bool useApiEnhancedEapi = false,
    String? customHost,
    String? overrideOs,
    CancelToken? playbackCancel,
  }) async {
    final cookieStr = _activeCookieString(includeUserCookie: includeUserCookie);
    final cookieMap = _parseCookieMap(cookieStr);
    final nowSec = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final reqId =
        '${DateTime.now().millisecondsSinceEpoch}_${_random.nextInt(1000).toString().padLeft(4, '0')}';

    final effectiveOs = overrideOs ?? 'pc';
    final effectiveOsver = effectiveOs == 'osx'
        ? '15.5'
        : (useApiEnhancedEapi
            ? 'Microsoft-Windows-10-Professional-build-19045-64bit'
            : '10.0.22631');
    final effectiveAppver = effectiveOs == 'osx'
        ? '3.1.10.5100'
        : (useApiEnhancedEapi ? '3.1.17.204416' : '3.0.18.203152');

    final headerObj = <String, dynamic>{
      'osver': effectiveOsver,
      'deviceId': _deviceId,
      'os': effectiveOs,
      'appver': effectiveAppver,
      'versioncode': '140',
      'mobilename': '',
      'buildver': nowSec,
      'resolution': '1920x1080',
      '__csrf': cookieMap['__csrf'] ?? '',
      'channel': 'netease',
      'requestId': reqId,
      if (cookieMap['MUSIC_U'] != null) 'MUSIC_U': cookieMap['MUSIC_U'],
      if (cookieMap['MUSIC_A'] != null) 'MUSIC_A': cookieMap['MUSIC_A'],
      if (cookieMap['NMTID'] != null) 'NMTID': cookieMap['NMTID'],
      if (checkToken != null && checkToken.isNotEmpty)
        'X-antiCheatToken': checkToken,
    };

    final payload = <String, dynamic>{
      ...data,
      'header': useApiEnhancedEapi ? headerObj : jsonEncode(headerObj),
      'e_r': false,
    };

    final eapiPath = apiPath.replaceFirst('/api/', '/eapi/');
    final encrypted = NeteaseCrypto.eapi(apiPath, payload);
    final host = customHost ??
        (useApiEnhancedEapi
            ? 'https://interfacepc.music.163.com'
            : _interfaceHost);
    final eapiCookie = useApiEnhancedEapi
        ? headerObj.entries
            .map((e) =>
                '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value.toString())}')
            .join('; ')
        : cookieStr;

    final response = await _dio.post(
      '$host$eapiPath',
      data: encrypted,
      cancelToken: playbackCancel,
      options: Options(
        extra: playbackCancel == null ? null : {'noRetry': true},
        validateStatus: playbackCancel == null ? null : (code) => code == 200,
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.plain,
        headers: {
          ...kNeteaseMediaHeaders,
          if (useApiEnhancedEapi)
            'User-Agent': effectiveOs == 'osx'
                ? 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36'
                : 'NeteaseMusic 9.0.90/5038 (iPhone; iOS 16.2; zh_CN)',
          'Cookie': eapiCookie,
          'Origin': _musicHost,
        },
      ),
    );
    final decoded = _decodeJsonResponse(response.data);
    if (apiPath == '/api/listen/together/sync/playlist/get') {
      final date = response.headers.value('date');
      if (date != null) {
        try {
          decoded['_roomTimeMs'] = HttpDate.parse(date).millisecondsSinceEpoch + 500;
        } on FormatException {
          // Use the device clock when no valid server date is available.
        } on HttpException {
          // Some proxies replace Date with a non-HTTP value.
        }
      }
    }
    return (decoded, _extractSetCookies(response.headers));
  }

  /// Reports track startplay to NetEase Cloud Music so the track appears in "最近播放".
  Future<void> reportStartPlay({
    required String songId,
    String sourceId = '',
  }) async {
    if (!hasCookie || !_scrobbleEnabled) return;
    final cleanSongId = songId.trim();
    if (!RegExp(r'^[1-9]\d{0,23}$').hasMatch(cleanSongId)) return;
    if (_useExternalServer) return;
    try {
      final logs = jsonEncode([
        {
          'action': 'startplay',
          'json': {
            'id': int.tryParse(cleanSongId) ?? cleanSongId,
            'type': 'song',
            'mainsite': '1',
            'mainsiteWeb': '1',
            'content': 'id=$sourceId',
          },
        },
      ]);
      await _postEapi(
        '/api/feedback/weblog',
        {'logs': logs},
        useApiEnhancedEapi: true,
        customHost: _clientLogHost,
        overrideOs: 'osx',
      );
    } catch (e) {
      debugPrint('reportStartPlay error: $e');
    }
  }

  /// Reports actual played duration (seconds) to NetEase Cloud Music so it counts toward
  /// listening duration, play ranking (听歌排行), Radar taste, and annual report.
  Future<void> reportPlayEnd({
    required String songId,
    required int playedSeconds,
    String sourceId = '',
    bool finished = true,
  }) async {
    if (!hasCookie || !_scrobbleEnabled || playedSeconds < 5) return;
    final cleanSongId = songId.trim();
    if (!RegExp(r'^[1-9]\d{0,23}$').hasMatch(cleanSongId)) return;
    final safeSeconds = playedSeconds.clamp(5, 3600);
    try {
      if (_useExternalServer) {
        await _getExternal(
          '/scrobble',
          params: {
            'id': cleanSongId,
            'sourceid': sourceId,
            'time': safeSeconds,
          },
          withTimestamp: true,
        );
        return;
      }
      final logs = jsonEncode([
        {
          'action': 'play',
          'json': {
            'download': 0,
            'end': finished ? 'playend' : 'ui',
            'id': int.tryParse(cleanSongId) ?? cleanSongId,
            'sourceId': sourceId,
            'time': safeSeconds,
            'type': 'song',
            'wifi': 0,
            'source': 'list',
            'mainsite': '1',
            'mainsiteWeb': '1',
            'content': 'id=$sourceId',
          },
        },
      ]);
      await _postEapi(
        '/api/feedback/weblog',
        {'logs': logs},
        useApiEnhancedEapi: true,
        customHost: _clientLogHost,
        overrideOs: 'osx',
      );
    } catch (e) {
      debugPrint('reportPlayEnd error: $e');
    }
  }

  Future<Map<String, dynamic>> _getExternal(
    String path, {
    Map<String, dynamic>? params,
    bool withTimestamp = false,
    bool includeCookie = true,
    CancelToken? playbackCancel,
  }) async {
    final query = <String, dynamic>{...?params};
    if (withTimestamp) {
      query['timestamp'] = DateTime.now().millisecondsSinceEpoch;
    }
    if (includeCookie && _cookie.isNotEmpty) {
      query['cookie'] = _cookie;
    }
    final response = await _dio.get(
      '$_baseUrl$path',
      queryParameters: query,
      cancelToken: playbackCancel,
      options: playbackCancel == null
          ? null
          : Options(
              extra: {'noRetry': true},
              responseType: ResponseType.plain,
              validateStatus: (code) => code == 200,
            ),
    );
    return _decodeJsonResponse(response.data);
  }

  Future<(bool, String)> testConnection([String? candidateUrl]) async {
    if (!_useExternalServer && candidateUrl == null) {
      try {
        final list = await personalizedNewSongs(limit: 1);
        if (list.isNotEmpty) {
          return (true, '网络连接正常，服务已就绪');
        }
        return (true, '网络连接正常');
      } catch (e) {
        return (false, '连接曲库服务失败，请检查网络设置');
      }
    }
    final url = candidateUrl == null ? _baseUrl : _normalizeBaseUrl(candidateUrl);
    try {
      final response = await _dio.get(
        '$url/login/status',
        queryParameters: {'timestamp': DateTime.now().millisecondsSinceEpoch},
      );
      if (response.statusCode == 200) {
        return (true, '自定义服务连接成功');
      }
      return (false, '自定义服务响应异常，请检查地址');
    } catch (e) {
      return (false, '无法连接到自定义服务，请检查网络或地址');
    }
  }

  // ==================== Auth ====================

  Future<String?> getQrKey() async {
    if (_useExternalServer) {
      final data = await _getExternal(
        '/login/qr/key',
        withTimestamp: true,
        includeCookie: false,
      );
      return (data['data'] as Map?)?['unikey']?.toString();
    }
    final (data, _) = await _postWeapi(
      '/weapi/login/qrcode/unikey',
      {'type': 1},
      includeUserCookie: false,
    );
    return data['unikey']?.toString();
  }

  Future<String?> createQrUrl(String key) async {
    if (_useExternalServer) {
      final data = await _getExternal(
        '/login/qr/create',
        params: {'key': key, 'qrimg': 'true'},
        withTimestamp: true,
        includeCookie: false,
      );
      return (data['data'] as Map?)?['qrurl']?.toString();
    }
    return 'https://music.163.com/login?codekey=$key';
  }

  Future<QrCheckResult> checkQr(String key) async {
    if (_useExternalServer) {
      final data = await _getExternal(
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
    final (data, setCookie) = await _postWeapi(
      '/weapi/login/qrcode/client/login',
      {'key': key, 'type': 1},
      includeUserCookie: false,
    );
    return QrCheckResult(
      code: (data['code'] as num?)?.toInt() ?? 0,
      message: (data['message'] ?? '').toString(),
      cookie: setCookie,
    );
  }

  Future<(bool, String)> sendCaptcha(String phone) async {
    if (_useExternalServer) {
      final data = await _getExternal(
        '/captcha/sent',
        params: {'phone': phone},
        withTimestamp: true,
        includeCookie: false,
      );
      final code = (data['code'] as num?)?.toInt() ?? 0;
      return code == 200
          ? (true, '验证码已发送')
          : (false, (data['message'] ?? data['msg'] ?? '发送失败 ($code)').toString());
    }
    final token = await fetchCheckTokenV3();
    final (data, _) = await _postWeapi(
      '/weapi/sms/captcha/sent',
      {
        'ctcode': '86',
        'secrete': 'music_middleuser_pclogin',
        'cellphone': phone,
      },
      includeUserCookie: false,
      checkToken: token,
    );
    final code = (data['code'] as num?)?.toInt() ?? 0;
    return code == 200
        ? (true, '验证码已发送，请注意查收短信')
        : (false, (data['message'] ?? data['msg'] ?? '发送失败，请稍后重试').toString());
  }

  Future<(bool, String)> loginCellphone({
    required String phone,
    required String captcha,
  }) async {
    if (_useExternalServer) {
      final data = await _getExternal(
        '/login/cellphone',
        params: {'phone': phone, 'captcha': captcha},
        withTimestamp: true,
        includeCookie: false,
      );
      final code = (data['code'] as num?)?.toInt() ?? 0;
      if (code == 200) {
        final cookieStr = (data['cookie'] ?? '').toString();
        if (cookieStr.isNotEmpty) await setCookie(cookieStr);
        final profile = data['profile'] as Map?;
        if (profile != null) {
          _currentUser = NeteaseUser.fromJson(Map<String, dynamic>.from(profile));
        }
        return (true, '登录成功');
      }
      return (false, (data['message'] ?? data['msg'] ?? '登录失败，请稍后重试').toString());
    }

    final token = await fetchCheckTokenV3();
    final loginPayload = <String, dynamic>{
      'type': '1',
      'https': 'true',
      'phone': phone,
      'countrycode': '86',
      'captcha': captcha,
      'remember': 'true',
      'secureCaptcha': '',
    };

    // Attempt 1: /weapi/w/login/cellphone (matches api-enhanced login_cellphone)
    var (data, respCookie) = await _postWeapi(
      '/weapi/w/login/cellphone',
      loginPayload,
      includeUserCookie: false,
      checkToken: token,
    );
    var code = (data['code'] as num?)?.toInt() ?? 0;

    // Attempt 2: fallback to EAPI /api/w/login/cellphone if weapi triggers risk control
    if (code != 200) {
      final eapiToken = await fetchCheckTokenV3();
      final (eapiData, eapiCookie) = await _postEapi(
        '/api/w/login/cellphone',
        {
          ...loginPayload,
          'checkToken': eapiToken,
        },
        includeUserCookie: false,
        checkToken: eapiToken,
        useApiEnhancedEapi: true,
      );
      final eapiCode = (eapiData['code'] as num?)?.toInt() ?? 0;
      if (eapiCode == 200) {
        data = eapiData;
        respCookie = eapiCookie;
        code = eapiCode;
      }
    }

    if (code == 200) {
      final bodyCookie = (data['cookie'] ?? '').toString().trim();
      final effectiveCookie = respCookie.isNotEmpty ? respCookie : bodyCookie;
      if (effectiveCookie.isNotEmpty) {
        await setCookie(effectiveCookie);
      }
      final profile = data['profile'] as Map?;
      if (profile != null) {
        _currentUser = NeteaseUser.fromJson(Map<String, dynamic>.from(profile));
      }
      return (true, '登录成功');
    }
    final rawMsg = (data['message'] ?? data['msg'] ?? '').toString().trim();
    if (rawMsg.contains('风险') || code == -462 || code == 8821) {
      return (false, '网易云触发安全风控，建议稍后重试或切换「扫码登录」');
    }
    return (false, rawMsg.isNotEmpty ? rawMsg : '登录失败，请检查验证码后重试');
  }

  Future<NeteaseUser?> fetchUserAccount() async {
    final rev = sessionRevision.value;
    if (!hasCookie) {
      _currentUser = null;
      return null;
    }
    try {
      if (_useExternalServer) {
        final data = await _getExternal('/login/status', withTimestamp: true);
        if (rev != sessionRevision.value) return _currentUser;
        final profile = (data['data'] as Map?)?['profile'] as Map?;
        if (profile != null && profile['userId'] != null) {
          _currentUser = NeteaseUser.fromJson(Map<String, dynamic>.from(profile));
          return _currentUser;
        }
        _currentUser = null;
      } else {
        final (data, _) = await _postWeapi('/weapi/w/nuser/account/get', {});
        if (rev != sessionRevision.value) return _currentUser;
        final profile = data['profile'] as Map?;
        if (profile != null && profile['userId'] != null) {
          _currentUser = NeteaseUser.fromJson(Map<String, dynamic>.from(profile));
          return _currentUser;
        }
        _currentUser = null;
      }
    } catch (e) {
      debugPrint('fetchUserAccount error: $e');
    }
    return null;
  }

  // ==================== Discovery & Playlists ====================

  Future<List<PlaylistBrief>> radarPlaylists() async {
    try {
      final Map<String, dynamic> data;
      if (_useExternalServer) {
        data = await _getExternal(
          '/homepage/block/page',
          params: {'refresh': 'true'},
          withTimestamp: true,
        );
      } else {
        final (res, _) = await _postWeapi(
          '/weapi/homepage/block/page',
          {'refresh': true},
        );
        data = res;
      }

      final blocks = (data['data'] as Map?)?['blocks'] as List? ?? [];
      final radars = <PlaylistBrief>[];
      final seen = <int>{};

      for (final rawBlock in blocks) {
        if (rawBlock is! Map) continue;
        final blockCode = (rawBlock['blockCode'] ?? '').toString();
        final showType = (rawBlock['showType'] ?? '').toString();
        final uiTitle = ((rawBlock['uiElement'] as Map?)?['subTitle']
                as Map?)?['title']
            ?.toString() ??
            '';
        final isRadarBlock = blockCode == 'HOMEPAGE_BLOCK_MGC_PLAYLIST' ||
            uiTitle.contains('雷达') ||
            showType.contains('MGC');
        if (!isRadarBlock) continue;

        final creatives = rawBlock['creatives'] as List? ?? [];
        for (final creative in creatives) {
          if (creative is! Map) continue;
          final id = int.tryParse((creative['creativeId'] ?? '0').toString()) ?? 0;
          if (id <= 0 || seen.contains(id)) continue;

          final ui = creative['uiElement'] as Map? ?? {};
          final mainTitle = (ui['mainTitle'] as Map?)?['title']?.toString() ?? '';
          final subTitle = (ui['subTitle'] as Map?)?['title']?.toString() ?? '';
          final picUrl = normalizeMusicImageUrl(
            ((ui['image'] as Map?)?['imageUrl'] ?? '').toString(),
          );
          final ext = creative['creativeExtInfoVO'] as Map? ?? {};
          final playCount = (ext['playCount'] as num?)?.toInt() ?? 0;
          final labelTexts = (ui['labelTexts'] as List? ?? [])
              .map((e) => e.toString())
              .where((s) => s.isNotEmpty)
              .join(' · ');

          seen.add(id);
          radars.add(
            PlaylistBrief(
              id: id,
              name: mainTitle.isNotEmpty ? mainTitle : labelTexts,
              picUrl: picUrl,
              playCount: playCount,
              description: subTitle.isNotEmpty ? subTitle : labelTexts,
            ),
          );
        }
      }

      // Also include any radar playlists returned by recommendResource that weren't in homepage block
      if (hasCookie) {
        try {
          final rec = await recommendPlaylists();
          for (final pl in rec) {
            if (pl.name.contains('雷达') && !seen.contains(pl.id)) {
              seen.add(pl.id);
              radars.add(pl);
            }
          }
        } catch (_) {}
      }

      // Refresh each radar playlist's daily cover in parallel via lightweight
      // playlist detail so daily-updated covers are always fetched fresh.
      if (radars.isNotEmpty) {
        final refreshed = await Future.wait(
          radars.map((pl) async {
            final freshCover = await fetchPlaylistFreshCover(pl.id);
            if (freshCover.isNotEmpty && freshCover != pl.picUrl) {
              return PlaylistBrief(
                id: pl.id,
                name: pl.name,
                picUrl: freshCover,
                playCount: pl.playCount,
                trackCount: pl.trackCount,
                description: pl.description,
                creatorName: pl.creatorName,
              );
            }
            return pl;
          }),
        );
        return refreshed;
      }

      return radars;
    } catch (e) {
      debugPrint('radarPlaylists error: $e');
      return const [];
    }
  }

  /// Lightweight fetch for a playlist's latest cover image URL (e.g. daily
  /// radar playlists whose cover changes every day).
  Future<String> fetchPlaylistFreshCover(int id) async {
    if (id <= 0) return '';
    try {
      final Map<String, dynamic> data;
      if (_useExternalServer) {
        data = await _getExternal(
          '/playlist/detail',
          params: {'id': id, 's': 0},
          withTimestamp: true,
        );
      } else {
        final (res, _) = await _postEapi(
          '/api/v6/playlist/detail',
          {'id': id, 'n': 1, 's': 0},
        );
        data = res;
      }
      final pl = data['playlist'] as Map?;
      if (pl == null) return '';
      final cover = normalizeMusicImageUrl(
        (pl['coverImgUrl'] ?? pl['picUrl'] ?? '').toString(),
      );
      if (cover.isNotEmpty) return cover;
      final tracks = pl['tracks'] as List? ?? const [];
      if (tracks.isNotEmpty && tracks.first is Map) {
        final al = (tracks.first as Map)['al'] as Map?;
        final trackCover = normalizeMusicImageUrl(
          (al?['picUrl'] ?? '').toString(),
        );
        if (trackCover.isNotEmpty) return trackCover;
      }
      return '';
    } catch (_) {
      return '';
    }
  }

  Future<SearchSuggestResult> searchSuggest(String keywords) async {
    final q = keywords.trim();
    if (q.isEmpty) return const SearchSuggestResult();
    try {
      final Future<Map<String, dynamic>> kwFuture;
      final Future<Map<String, dynamic>> webFuture;
      if (_useExternalServer) {
        kwFuture = _getExternal(
          '/search/suggest',
          params: {'keywords': q, 'type': 'mobile'},
        );
        webFuture = _getExternal('/search/suggest', params: {'keywords': q});
      } else {
        kwFuture = _postWeapi('/weapi/search/suggest/keyword', {'s': q})
            .then((v) => v.$1);
        webFuture =
            _postWeapi('/weapi/search/suggest/web', {'s': q}).then((v) => v.$1);
      }

      final responses = await Future.wait([kwFuture, webFuture]);
      final kwRes = responses[0]['result'] as Map? ?? {};
      final webRes = responses[1]['result'] as Map? ?? {};

      final kwList = (kwRes['allMatch'] as List? ?? [])
          .whereType<Map>()
          .map((e) => (e['keyword'] ?? '').toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();

      final songList = (webRes['songs'] as List? ?? [])
          .whereType<Map>()
          .take(5)
          .map((e) => songFromJson(Map<String, dynamic>.from(e)))
          .toList();

      final artistList = (webRes['artists'] as List? ?? [])
          .whereType<Map>()
          .take(4)
          .map((e) => (e['name'] ?? '').toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();

      return SearchSuggestResult(
        keywords: kwList,
        songs: songList,
        artists: artistList,
      );
    } catch (e) {
      debugPrint('searchSuggest error: $e');
      return const SearchSuggestResult();
    }
  }

  Future<List<PlaylistBrief>> discoverPlaylists({
    required int offset,
    int limit = 30,
    String category = '全部',
  }) async {
    final params = {
      'cat': category,
      'order': 'hot',
      'offset': offset,
      'limit': limit,
    };
    final data = _useExternalServer
        ? await _getExternal(
            '/top/playlist',
            params: params,
            withTimestamp: true,
          )
        : (await _postWeapi('/weapi/playlist/list', {
            ...params,
            'total': true,
          })).$1;
    if (data['code'] != 200 || data['playlists'] is! List) {
      throw StateError('暂时无法获取更多歌单');
    }
    return (data['playlists'] as List)
        .whereType<Map<String, dynamic>>()
        .map(PlaylistBrief.fromJson)
        .toList();
  }

  Future<List<PlaylistBrief>> recommendPlaylists() async {
    if (_useExternalServer) {
      if (hasCookie) {
        try {
          final data = await _getExternal('/recommend/resource', withTimestamp: true);
          final list = data['recommend'] as List?;
          if (list != null && list.isNotEmpty) {
            return list
                .whereType<Map>()
                .map((e) => PlaylistBrief.fromJson(Map<String, dynamic>.from(e)))
                .toList();
          }
        } catch (_) {}
      }
      final data = await _getExternal('/personalized', params: {'limit': 12});
      final list = data['result'] as List? ?? [];
      return list
          .whereType<Map>()
          .map((e) => PlaylistBrief.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }

    if (hasCookie) {
      try {
        final (data, _) = await _postWeapi('/weapi/v1/discovery/recommend/resource', {});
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
    final (data, _) = await _postWeapi(
      '/weapi/personalized/playlist',
      {'limit': 12, 'total': true, 'n': 1000},
    );
    final list = data['result'] as List? ?? [];
    return list
        .whereType<Map>()
        .map((e) => PlaylistBrief.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<MediaItem>> recommendSongs() async {
    if (_useExternalServer) {
      if (hasCookie) {
        try {
          final data = await _getExternal(
            '/recommend/songs',
            withTimestamp: true,
          );
          final list = (data['data'] as Map?)?['dailySongs'] as List?;
          if (list != null && list.isNotEmpty) {
            return list
                .whereType<Map>()
                .map((e) => songFromJson(Map<String, dynamic>.from(e)))
                .toList();
          }
        } catch (_) {}
      }
      return personalizedNewSongs(limit: 20);
    }

    if (hasCookie) {
      try {
        final (data, _) = await _postWeapi(
          '/weapi/v3/discovery/recommend/songs',
          {},
        );
        final list = (data['data'] as Map?)?['dailySongs'] as List?;
        if (list != null && list.isNotEmpty) {
          return list
              .whereType<Map>()
              .map((e) => songFromJson(Map<String, dynamic>.from(e)))
              .toList();
        }
      } catch (e) {
        debugPrint('recommendSongs fallback to personalizedNewSongs: $e');
      }
    }
    return personalizedNewSongs(limit: 20);
  }

  Future<List<MediaItem>> personalizedNewSongs({int limit = 20}) async {
    final Map<String, dynamic> data;
    if (_useExternalServer) {
      data = await _getExternal('/personalized/newsong', params: {'limit': limit});
    } else {
      final (res, _) = await _postWeapi(
        '/weapi/personalized/newsong',
        {'type': 'recommend', 'limit': limit, 'areaId': 0},
      );
      data = res;
    }

    final list = data['result'] as List? ?? [];
    return list.whereType<Map>().map((raw) {
      final map = Map<String, dynamic>.from(raw);
      final song = map['song'] as Map?;
      return songFromJson({
        ...?song?.cast<String, dynamic>(),
        'id': map['id'],
        'name': map['name'],
        'al': {
          ...?(song?['album'] as Map?),
          if (map['picUrl'] != null) 'picUrl': map['picUrl'],
        },
      });
    }).toList();
  }

  Future<List<ArtistBrief>> topArtists({int limit = 15}) async {
    final Map<String, dynamic> data;
    if (_useExternalServer) {
      data = await _getExternal('/top/artists', params: {'limit': limit});
    } else {
      final (res, _) = await _postWeapi(
        '/weapi/artist/top',
        {'limit': limit, 'offset': 0, 'total': true},
      );
      data = res;
    }
    final list = data['artists'] as List? ?? [];
    return list
        .whereType<Map>()
        .map((e) => ArtistBrief.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<PlaylistDetailInfo> playlistDetail(int id) async {
    final Map<String, dynamic> data;
    if (_useExternalServer) {
      data = await _getExternal('/playlist/detail', params: {'id': id});
    } else {
      final (res, _) = await _postEapi(
        '/api/v6/playlist/detail',
        {'id': id, 'n': 100000, 's': 8},
      );
      data = res;
    }

    final pl = (data['playlist'] as Map?) != null
        ? Map<String, dynamic>.from(data['playlist'] as Map)
        : <String, dynamic>{};
    final brief = PlaylistBrief.fromJson(pl);

    final trackIds = (pl['trackIds'] as List? ?? [])
        .whereType<Map>()
        .map((e) => (e['id'] as num?)?.toInt() ?? 0)
        .where((tid) => tid > 0)
        .toList();

    final inlineTracks = (pl['tracks'] as List? ?? [])
        .whereType<Map>()
        .map((e) => songFromJson(Map<String, dynamic>.from(e)))
        .toList();

    List<MediaItem> tracks = [];
    if (trackIds.isNotEmpty) {
      tracks = await resolvePlaylistTracks(
        trackIds: trackIds,
        inlineTracks: inlineTracks,
        fetchBatch: _fetchSongDetailBatch,
      );
    } else {
      tracks = inlineTracks;
    }

    return PlaylistDetailInfo(playlist: brief, tracks: tracks);
  }

  Future<List<MediaItem>> _fetchSongDetailBatch(List<int> ids) async {
    if (ids.isEmpty) return const [];
    final Map<String, dynamic> detailData;
    if (_useExternalServer) {
      detailData = await _getExternal(
        '/song/detail',
        params: {'ids': ids.join(',')},
      );
    } else {
      final (res, _) = await _postWeapi(
        '/weapi/v3/song/detail',
        {'c': jsonEncode(ids.map((tid) => {'id': tid}).toList())},
      );
      detailData = res;
    }
    final songs = detailData['songs'] as List? ?? const [];
    return songs
        .whereType<Map>()
        .map((e) => songFromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  /// Resolves all [trackIds] in their original order by reusing [inlineTracks]
  /// and fetching any missing IDs in bounded batches.
  @visibleForTesting
  static Future<List<MediaItem>> resolvePlaylistTracks({
    required List<int> trackIds,
    required List<MediaItem> inlineTracks,
    required Future<List<MediaItem>> Function(List<int> batch) fetchBatch,
    int batchSize = 500,
    int maxConcurrent = 3,
  }) async {
    final byId = <String, MediaItem>{
      for (final item in inlineTracks)
        if (item.id.isNotEmpty) item.id: item,
    };

    final seenMissing = <int>{};
    final missing = <int>[];
    for (final tid in trackIds) {
      if (tid > 0 && !byId.containsKey('$tid') && seenMissing.add(tid)) {
        missing.add(tid);
      }
    }

    if (missing.isNotEmpty) {
      final chunks = <List<int>>[];
      for (var i = 0; i < missing.length; i += batchSize) {
        final end = (i + batchSize < missing.length)
            ? i + batchSize
            : missing.length;
        chunks.add(missing.sublist(i, end));
      }

      for (var i = 0; i < chunks.length; i += maxConcurrent) {
        final end = (i + maxConcurrent < chunks.length)
            ? i + maxConcurrent
            : chunks.length;
        final results = await Future.wait(
          chunks.sublist(i, end).map((chunk) async {
            try {
              return await fetchBatch(chunk);
            } catch (e) {
              debugPrint('playlistDetail batch(${chunk.length}) error: $e');
              return const <MediaItem>[];
            }
          }),
        );
        for (final batch in results) {
          for (final item in batch) {
            if (item.id.isNotEmpty) byId[item.id] = item;
          }
        }
      }
    }

    final ordered = <MediaItem>[];
    final emitted = <String>{};
    for (final tid in trackIds) {
      final key = '$tid';
      final item = byId[key];
      if (item != null && emitted.add(key)) {
        ordered.add(item);
      }
    }
    return ordered;
  }

  Future<List<PlaylistBrief>> userPlaylists(int uid) async {
    final Map<String, dynamic> data;
    if (_useExternalServer) {
      data = await _getExternal(
        '/user/playlist',
        params: {'uid': uid, 'limit': 100},
        withTimestamp: true,
      );
    } else {
      final (res, _) = await _postWeapi(
        '/weapi/user/playlist',
        {'uid': uid, 'limit': 100, 'offset': 0, 'includeVideo': true},
      );
      data = res;
    }
    final list = data['playlist'] as List? ?? [];
    return list
        .whereType<Map>()
        .map((e) => PlaylistBrief.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  // ==================== Search, URL & Lyric ====================

  Future<SearchResults> searchCatalog(
    String keywords,
    SearchKind kind, {
    int limit = 30,
    int offset = 0,
  }) async {
    final query = keywords.trim();
    if (query.isEmpty) return const SearchResults();
    final params = {'type': kind.code, 'limit': limit, 'offset': offset};
    final data = _useExternalServer
        ? await _getExternal(
            '/cloudsearch',
            params: {...params, 'keywords': query},
          )
        : (await _postEapi('/api/cloudsearch/pc', {
            ...params,
            's': query,
            'total': true,
          })).$1;
    if (data['code'] == -462) throw const CatalogVerificationRequired();
    if (data['code'] != 200) throw StateError('搜索暂时不可用');
    return SearchResults.fromJson(kind, data['result'] as Map? ?? const {});
  }

  Future<String> songUrl(String songId, {String? level}) async {
    final info = await songPlayInfo(songId, level: level);
    return info.url;
  }

  final Map<String, ({SongPlayInfo info, DateTime expiresAt})> _playInfoCache =
      {};

  Future<void> preloadPlayInfo(String songId, {String? level}) async {
    try {
      await streamPlayInfo(songId, level: level);
    } catch (_) {}
  }

  Future<SongPlayInfo> streamPlayInfo(
    String songId, {
    String? level,
    bool forceRefresh = false,
  }) async {
    final selected =
        level ?? playbackLevel(_cellularLevel.isNotEmpty && await onCellular());
    return songPlayInfo(
      songId,
      level: selected,
      forceRefresh: forceRefresh,
    );
  }

  /// Purges all cached playback URLs for [songId] across quality levels so the
  /// next play or manual reload fetches a fresh signed CDN link.
  void invalidatePlayInfo(String songId) {
    if (songId.isEmpty) return;
    _playInfoCache.removeWhere((key, _) => key.startsWith('$songId|'));
  }

  Future<SongPlayInfo> songPlayInfo(
    String songId, {
    String? level,
    bool forceRefresh = false,
  }) async {
    final rev = sessionRevision.value;
    final targetLevel = level ?? _audioLevel;
    final cacheKey = '$songId|$targetLevel';
    final now = DateTime.now();
    if (!forceRefresh) {
      final cached = _playInfoCache[cacheKey];
      if (cached != null && cached.expiresAt.isAfter(now)) {
        return cached.info;
      }
    } else {
      _playInfoCache.remove(cacheKey);
    }
    final external = _useExternalServer;
    final base = _baseUrl;
    bool current() =>
        rev == sessionRevision.value &&
        external == _useExternalServer &&
        base == _baseUrl;
    const changed = SongPlayInfo(
      url: '',
      failure: PlayLinkFailure.sessionChanged,
    );
    // Keep the entire lookup within the player's 20 s deadline, including
    // connectivity detection, optional anonymous registration and retries.
    final elapsed = Stopwatch()..start();
    if (!external && !hasCookie && _anonCookie.isEmpty) {
      await _ensureAnonymousCookie();
      if (!current()) return changed;
    }
    var retried = false;
    var resolved = const SongPlayInfo(url: '');
    final attempts = [
      (level: targetLevel, legacy: false),
      if (targetLevel != 'standard') (level: 'standard', legacy: false),
      (level: targetLevel, legacy: true),
    ];
    for (final attempt in attempts) {
      if (!attempt.legacy && resolved.failure == PlayLinkFailure.unsupported) {
        continue;
      }
      Future<SongPlayInfo> request() => _requestPlayLink(
        songId,
        attempt.level,
        legacy: attempt.legacy,
        alternateHost: !external && retried,
        remaining: const Duration(seconds: 18) - elapsed.elapsed,
      );
      resolved = await request();
      if (!current()) return changed;
      // Retry transport failures once. Keep custom servers isolated and use
      // the second official host only for the built-in service.
      if (!retried && resolved.failure == PlayLinkFailure.network) {
        retried = true;
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (!current()) return changed;
        resolved = await request();
        if (!current()) return changed;
      }
      if (resolved.failure != PlayLinkFailure.unavailable &&
          resolved.failure != PlayLinkFailure.unsupported) {
        break;
      }
    }
    if (resolved.url.isNotEmpty) {
      if (rev == sessionRevision.value) {
        final cacheNow = DateTime.now();
        if (_playInfoCache.length >= 48) {
          _playInfoCache.removeWhere((_, v) => v.expiresAt.isBefore(cacheNow));
          while (_playInfoCache.length >= 48) {
            _playInfoCache.remove(_playInfoCache.keys.first);
          }
        }
        _playInfoCache[cacheKey] = (
          info: resolved,
          expiresAt: cacheNow.add(const Duration(minutes: 6)),
        );
      }
      return resolved;
    }
    return resolved;
  }

  Future<SongPlayInfo> _requestPlayLink(
    String songId,
    String level, {
    required bool legacy,
    required bool alternateHost,
    required Duration remaining,
  }) async {
    if (remaining <= Duration.zero) {
      return const SongPlayInfo(url: '', failure: PlayLinkFailure.network);
    }
    final cancel = CancelToken();
    const limit = Duration(seconds: 9);
    final timer = Timer(remaining < limit ? remaining : limit, cancel.cancel);
    try {
      final bitrate = switch (level) {
        'standard' => 128000,
        'higher' => 192000,
        'exhigh' => 320000,
        _ => 999000,
      };
      final Map<String, dynamic> data;
      if (_useExternalServer) {
        data = await _getExternal(
          legacy ? '/song/url' : '/song/url/v1',
          params: {'id': songId, if (legacy) 'br': bitrate else 'level': level},
          withTimestamp: true,
          playbackCancel: cancel,
        );
      } else {
        final numericId = int.tryParse(songId) ?? songId;
        final (res, _) = await _postEapi(
          legacy
              ? '/api/song/enhance/player/url'
              : '/api/song/enhance/player/url/v1',
          {
            'ids': '[$numericId]',
            if (legacy)
              'br': bitrate
            else ...{
              'level': level,
              'encodeType': 'flac',
              if (level == 'sky') 'immerseType': 'c51',
            },
          },
          customHost: alternateHost ? 'https://interfacepc.music.163.com' : null,
          playbackCancel: cancel,
        );
        data = res;
      }
      return _parsePlayLink(data, legacy ? 'standard' : level);
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      return SongPlayInfo(
        url: '',
        failure: switch (status) {
          401 => PlayLinkFailure.login,
          404 || 405 => PlayLinkFailure.unsupported,
          null || 408 || >= 500 => PlayLinkFailure.network,
          _ => PlayLinkFailure.service,
        },
      );
    } on FormatException {
      return const SongPlayInfo(url: '', failure: PlayLinkFailure.unsupported);
    } catch (_) {
      return const SongPlayInfo(url: '', failure: PlayLinkFailure.service);
    } finally {
      timer.cancel();
    }
  }

  static SongPlayInfo _parsePlayLink(Map<String, dynamic> data, String level) {
    int? number(Object? value) =>
        value is num ? value.toInt() : int.tryParse('$value');
    const login = SongPlayInfo(url: '', failure: PlayLinkFailure.login);
    const service = SongPlayInfo(url: '', failure: PlayLinkFailure.service);
    const unsupported = SongPlayInfo(
      url: '',
      failure: PlayLinkFailure.unsupported,
    );
    final code = number(data['code']);
    if (code == 301 || code == 401) return login;
    if (code == 404 || code == 405) return unsupported;
    if (code != null && code != 200) return service;
    final entries = data['data'];
    if (entries is! List) return unsupported;
    if (entries.isEmpty) {
      return const SongPlayInfo(url: '', failure: PlayLinkFailure.unavailable);
    }
    final item = entries.first;
    if (item is! Map) return service;
    final status = number(item['code']);
    if (status == 301 || status == 401) return login;
    if (status == 403 || (status != null && status < 0)) return service;
    if (status != null && status != 200) {
      return const SongPlayInfo(url: '', failure: PlayLinkFailure.unavailable);
    }
    final raw = item['url'];
    final uri = raw is String ? Uri.tryParse(raw.trim()) : null;
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return const SongPlayInfo(url: '', failure: PlayLinkFailure.unavailable);
    }
    return SongPlayInfo(
      url: uri.scheme == 'http'
          ? 'https${raw.trim().substring(4)}'
          : raw.trim(),
      level: (item['level'] ?? level).toString(),
      type: (item['type'] ?? '').toString(),
      br: number(item['br']) ?? 0,
      size: number(item['size']) ?? 0,
    );
  }

  /// Fetches the current logged-in user's NetEase Cloud Drive (音乐云盘) songs.
  Future<CloudDriveResult> getUserCloud({
    int limit = 50,
    int offset = 0,
  }) async {
    if (!hasCookie) {
      throw StateError('请先登录网易云音乐账号');
    }
    final Map<String, dynamic> data;
    if (_useExternalServer) {
      data = await _getExternal(
        '/user/cloud',
        params: {'limit': limit, 'offset': offset},
        withTimestamp: true,
      );
    } else {
      final (res, _) = await _postEapi('/api/v1/cloud/get', {
        'limit': limit,
        'offset': offset,
      });
      data = res;
    }
    final code = (data['code'] as num?)?.toInt() ?? 0;
    if (code != 200) {
      final msg = (data['message'] ?? data['msg'] ?? '').toString().trim();
      throw StateError(msg.isNotEmpty ? msg : '获取音乐云盘失败，请稍后重试');
    }
    return CloudDriveResult.fromJson(data);
  }

  /// Deletes one or more songs from the user's NetEase Cloud Drive.
  Future<({bool ok, String message})> deleteUserCloudSongs(
    List<String> songIds,
  ) async {
    if (!hasCookie) {
      return (ok: false, message: '请先登录网易云音乐账号');
    }
    final cleanIds = songIds
        .map((id) => id.trim())
        .where((id) => RegExp(r'^[1-9]\d{0,23}$').hasMatch(id))
        .toList(growable: false);
    if (cleanIds.isEmpty) {
      return (ok: false, message: '未选择有效的云盘歌曲');
    }

    try {
      final Map<String, dynamic> data;
      if (_useExternalServer) {
        data = await _getExternal(
          '/user/cloud/del',
          params: {'id': cleanIds.join(',')},
          withTimestamp: true,
        );
      } else {
        final numericIds = cleanIds
            .map((id) => int.tryParse(id) ?? id)
            .toList(growable: false);
        final (res, _) = await _postEapi('/api/cloud/del', {
          'songIds': jsonEncode(numericIds),
        });
        data = res;
      }
      final code = (data['code'] as num?)?.toInt() ?? 0;
      if (code == 200) {
        return (ok: true, message: '已从音乐云盘删除 ${cleanIds.length} 首歌曲');
      }
      final msg = (data['message'] ?? data['msg'] ?? '').toString().trim();
      return (ok: false, message: msg.isNotEmpty ? msg : '删除云盘歌曲失败，请稍后重试');
    } catch (e) {
      debugPrint('deleteUserCloudSongs error: $e');
      return (ok: false, message: '删除云盘歌曲时遇到网络问题，请重试');
    }
  }

  /// Parses default `(title, artist)` metadata from an audio filename.
  static (String, String) parseAudioFilename(String rawPath) {
    final normalized = rawPath.replaceAll('\\', '/');
    final base = p.posix.basenameWithoutExtension(normalized).trim();
    if (base.contains(' - ')) {
      final idx = base.indexOf(' - ');
      final left = base.substring(0, idx).trim();
      final right = base.substring(idx + 3).trim();
      if (left.isNotEmpty && right.isNotEmpty) {
        return (right, left);
      }
    }
    return (base.isNotEmpty ? base : '未命名歌曲', '未知歌手');
  }

  /// Uploads a local audio file to the current user's NetEase Cloud Drive
  /// using the official 5-step pipeline (MD5 check -> NOS token -> NOS upload
  /// -> cloud info v2 -> cloud pub v2).
  Future<CloudUploadResult> uploadUserCloudSong(
    File file, {
    String? songName,
    String? artist,
    String? album,
    void Function(double progress, String stage)? onProgress,
  }) async {
    if (!hasCookie) {
      return const CloudUploadResult(ok: false, message: '请先登录网易云音乐账号');
    }
    if (!file.existsSync()) {
      return const CloudUploadResult(ok: false, message: '找不到要上传的音频文件');
    }
    if (_useExternalServer) {
      return const CloudUploadResult(
        ok: false,
        message: '请先关闭外部服务模式，使用内置直连上传到音乐云盘',
      );
    }

    try {
      final fileSize = await file.length();
      if (fileSize <= 0) {
        return const CloudUploadResult(ok: false, message: '音频文件为空，无法上传');
      }

      onProgress?.call(0.05, '正在校验文件...');
      final fileMd5 = (await md5.bind(file.openRead()).first).toString();
      final rawExt = p.extension(file.path).replaceFirst('.', '').toLowerCase();
      final ext = rawExt.isNotEmpty ? rawExt : 'mp3';
      final fileName = p.basename(file.path);
      final baseName = p.basenameWithoutExtension(file.path);
      final (parsedTitle, parsedArtist) = parseAudioFilename(file.path);
      final resolvedTitle = (songName != null && songName.trim().isNotEmpty)
          ? songName.trim()
          : parsedTitle;
      final resolvedArtist = (artist != null && artist.trim().isNotEmpty)
          ? artist.trim()
          : parsedArtist;
      final resolvedAlbum = (album != null && album.trim().isNotEmpty)
          ? album.trim()
          : '未知专辑';
      final bitrate = (ext == 'flac' || ext == 'wav' || ext == 'alac')
          ? 999000
          : 320000;

      // Step 1: Check whether NetEase already has this file (instant upload).
      onProgress?.call(0.15, '正在检查云端秒传...');
      final (checkRes, _) = await _postEapi('/api/cloud/upload/check', {
        'bitrate': '$bitrate',
        'ext': '',
        'length': fileSize,
        'md5': fileMd5,
        'songId': '0',
        'version': 1,
      });
      final checkCode = (checkRes['code'] as num?)?.toInt() ?? 0;
      if (checkCode != 200) {
        final msg = (checkRes['message'] ?? checkRes['msg'] ?? '')
            .toString()
            .trim();
        return CloudUploadResult(
          ok: false,
          message: msg.isNotEmpty ? msg : '云盘上传校验失败，请检查账号登录状态',
        );
      }
      final needUpload = checkRes['needUpload'] == true;
      final checkSongId = '${checkRes['songId'] ?? '0'}';

      // Step 2: Allocate NOS token & resourceId.
      onProgress?.call(0.25, '正在申请上传通道...');
      final (tokenRes, _) = await _postEapi('/api/nos/token/alloc', {
        'bucket': '',
        'ext': ext,
        'filename': baseName,
        'local': false,
        'nos_product': 3,
        'type': 'audio',
        'md5': fileMd5,
      });
      final tokenResult = tokenRes['result'];
      if ((tokenRes['code'] as num?)?.toInt() != 200 || tokenResult is! Map) {
        return const CloudUploadResult(
          ok: false,
          message: '申请云盘上传凭证失败，请稍后重试',
        );
      }

      final bucket = (tokenResult['bucket'] ?? 'jd-musicrep-privatecloud-audio-public')
          .toString();
      final nosToken = (tokenResult['token'] ?? '').toString();
      final objectKey = (tokenResult['objectKey'] ?? '').toString();
      final resourceId = '${tokenResult['resourceId'] ?? ''}';

      // Step 3: Upload raw bytes to NOS when not matched by instant upload.
      if (needUpload) {
        if (nosToken.isEmpty || objectKey.isEmpty) {
          return const CloudUploadResult(
            ok: false,
            message: '获取云盘存储地址失败，请重试',
          );
        }
        onProgress?.call(0.30, '正在上传音频...');
        final uploadHost = await _resolveNosUploadHost(bucket);
        final encodedKey = objectKey.replaceAll('/', '%2F');
        final uploadUrl =
            '$uploadHost/$bucket/$encodedKey?offset=0&complete=true&version=1.0';
        final uploader = Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 20),
            sendTimeout: const Duration(minutes: 10),
            receiveTimeout: const Duration(minutes: 2),
          ),
        );
        try {
          await uploader.post<dynamic>(
            uploadUrl,
            data: file.openRead(),
            options: Options(
              headers: {
                'x-nos-token': nosToken,
                'Content-MD5': fileMd5,
                'Content-Type': 'audio/mpeg',
                'Content-Length': fileSize.toString(),
              },
              validateStatus: (code) => code != null && code < 400,
            ),
            onSendProgress: (sent, total) {
              final denom = total > 0 ? total : fileSize;
              if (denom > 0) {
                final frac = (sent / denom).clamp(0.0, 1.0);
                onProgress?.call(0.30 + frac * 0.55, '正在上传音频...');
              }
            },
          );
        } finally {
          uploader.close();
        }
      }

      // Step 4: Register cloud track metadata.
      onProgress?.call(0.88, '正在写入歌曲信息...');
      final (infoRes, _) = await _postEapi('/api/upload/cloud/info/v2', {
        'md5': fileMd5,
        'songid': checkSongId,
        'filename': fileName,
        'song': resolvedTitle,
        'album': resolvedAlbum,
        'artist': resolvedArtist,
        'bitrate': '$bitrate',
        'resourceId': resourceId,
      });
      final infoCode = (infoRes['code'] as num?)?.toInt() ?? 0;
      if (infoCode != 200) {
        final msg = (infoRes['message'] ?? infoRes['msg'] ?? '')
            .toString()
            .trim();
        return CloudUploadResult(
          ok: false,
          message: msg.isNotEmpty ? msg : '写入云盘歌曲信息失败',
        );
      }
      final privateSongId = '${infoRes['songId'] ?? checkSongId}';

      // Step 5: Publish to the user's cloud library.
      onProgress?.call(0.95, '正在完成入库...');
      final (pubRes, _) = await _postEapi('/api/cloud/pub/v2', {
        'songid': privateSongId,
      });
      final pubCode = (pubRes['code'] as num?)?.toInt() ?? 0;
      if (pubCode != 200 && pubCode != 201) {
        final msg = (pubRes['message'] ?? pubRes['msg'] ?? '')
            .toString()
            .trim();
        return CloudUploadResult(
          ok: false,
          message: msg.isNotEmpty ? msg : '发布到音乐云盘失败',
        );
      }

      onProgress?.call(1.0, '上传完成');
      return CloudUploadResult(
        ok: true,
        songId: privateSongId,
        instantMatch: !needUpload,
        message: needUpload
            ? '已上传《$resolvedTitle》到音乐云盘'
            : '已秒传《$resolvedTitle》到音乐云盘',
      );
    } catch (e) {
      debugPrint('uploadUserCloudSong error: $e');
      return const CloudUploadResult(
        ok: false,
        message: '上传到音乐云盘失败，请检查网络或音频格式后重试',
      );
    }
  }

  Future<String> _resolveNosUploadHost(String bucket) async {
    try {
      final resp = await _dio.get<dynamic>(
        'https://wanproxy.127.net/lbs',
        queryParameters: {'version': '1.0', 'bucketname': bucket},
        options: Options(receiveTimeout: const Duration(seconds: 6)),
      );
      final data = _decodeJsonResponse(resp.data);
      final uploads = data['upload'];
      if (uploads is List && uploads.isNotEmpty) {
        final host = uploads.first.toString().trim();
        if (host.startsWith('http://') || host.startsWith('https://')) {
          return host.endsWith('/') ? host.substring(0, host.length - 1) : host;
        }
      }
    } catch (_) {}
    return 'http://45.127.129.8';
  }

  static String _decodeLocalLyrics(List<int> bytes) {
    if (bytes.length >= 2) {
      final first = bytes[0], second = bytes[1];
      if ((first == 0xff && second == 0xfe) ||
          (first == 0xfe && second == 0xff)) {
        return utf16.decode(bytes);
      }
      // A timestamp or metadata tag starts with '[' even without a BOM.
      if (first == 0x5b && second == 0) {
        return const Utf16Decoder().decodeUtf16Le(bytes);
      }
      if (first == 0 && second == 0x5b) {
        return const Utf16Decoder().decodeUtf16Be(bytes);
      }
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return gbk.decode(bytes);
    }
  }

  final _pendingLyrics = <String, Future<List<LyricLine>>>{};

  Future<List<LyricLine>> songLyric(String songId) =>
      _pendingLyrics.putIfAbsent(songId, () => _loadSongLyric(songId)
          .whenComplete(() { _pendingLyrics.remove(songId); }));

  Future<List<LyricLine>> _loadSongLyric(String songId) async {
    if (songId.startsWith('file:')) {
      try {
        final path = File.fromUri(Uri.parse(songId)).path;
        final file = File(p.setExtension(path, '.lrc'));
        return parseLrc(_decodeLocalLyrics(await file.readAsBytes()));
      } catch (_) {
        return const [];
      }
    }
    if (songId.isEmpty) return const [];
    try {
      final Map<String, dynamic> data;
      if (_useExternalServer) {
        var enhanced = <String, dynamic>{};
        try {
          enhanced = await _getExternal('/lyric/new', params: {'id': songId});
        } catch (_) {
          /* Older servers only support line lyrics. */
        }
        data =
            (enhanced['lrc']?['lyric'] ?? '').toString().isNotEmpty ||
                (enhanced['yrc']?['lyric'] ?? '').toString().isNotEmpty
            ? enhanced
            : await _getExternal('/lyric', params: {'id': songId});
      } else {
        final (res, _) = await _postEapi('/api/song/lyric/v1', {
          'id': songId,
          'cp': false,
          'tv': 0,
          'lv': 0,
          'rv': 0,
          'kv': 0,
          'yv': 0,
          'ytv': 0,
          'yrv': 0,
        });
        data = res;
      }
      String field(String key) =>
          (data[key] as Map?)?['lyric']?.toString() ?? '';
      return parseLrc(
        field('lrc'),
        tlyric: field('tlyric'),
        roman: field('romalrc'),
        yrc: field('yrc'),
        ytrans: field('ytlrc'),
        yroman: field('yromalrc'),
      );
    } catch (e) {
      debugPrint('songLyric error: $e');
      return const [];
    }
  }

  Future<bool> likeSong(String songId, {bool like = true}) async {
    try {
      if (_useExternalServer) {
        final data = await _getExternal(
          '/like',
          params: {'id': songId, 'like': like},
          withTimestamp: true,
        );
        return (data['code'] as num?)?.toInt() == 200;
      }
      final (data, _) = await _postWeapi(
        '/weapi/radio/like',
        {'alg': 'itembased', 'trackId': songId, 'like': like, 'time': '3'},
      );
      return (data['code'] as num?)?.toInt() == 200;
    } catch (_) {
      return false;
    }
  }

  Future<bool> addTrackToPlaylist({
    required int playlistId,
    required String songId,
  }) async {
    if (!hasCookie) return false;
    try {
      if (_useExternalServer) {
        final data = await _getExternal(
          '/playlist/tracks',
          params: {'op': 'add', 'pid': playlistId, 'tracks': songId},
          withTimestamp: true,
        );
        final status = (data['body'] as Map?)?['status'] ?? data['status'] ?? data['code'];
        return status == 200;
      }
      final (data, _) = await _postWeapi(
        '/weapi/playlist/manipulate/tracks',
        {
          'op': 'add',
          'pid': playlistId,
          'trackIds': '[$songId]',
          'imme': 'true',
        },
      );
      return (data['status'] as num?)?.toInt() == 200 ||
          (data['code'] as num?)?.toInt() == 200;
    } catch (e) {
      debugPrint('addTrackToPlaylist error: $e');
      return false;
    }
  }

  Future<Set<String>> fetchLikeList(int uid) async {
    if (uid <= 0) return {};
    try {
      final Map<String, dynamic> data;
      if (_useExternalServer) {
        data = await _getExternal(
          '/likelist',
          params: {'uid': uid},
          withTimestamp: true,
        );
      } else {
        final (res, _) = await _postEapi('/api/song/like/get', {'uid': uid});
        data = res;
      }
      final ids = data['ids'] as List? ?? [];
      return ids.map((e) => e.toString()).toSet();
    } catch (_) {
      return {};
    }
  }

  Future<List<MediaItem>> personalFm() async {
    try {
      final Map<String, dynamic> data;
      if (_useExternalServer) {
        data = await _getExternal('/personal_fm', withTimestamp: true);
      } else {
        final (res, _) = await _postWeapi('/weapi/v1/radio/get', {});
        data = res;
      }
      final list = data['data'] as List? ?? [];
      return list
          .whereType<Map>()
          .map((e) => songFromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (e) {
      debugPrint('personalFm error: $e');
      return const [];
    }
  }

  Future<List<SongComment>> songComments(String songId, {int limit = 25}) async {
    if (songId.isEmpty) return const [];
    try {
      final Map<String, dynamic> data;
      if (_useExternalServer) {
        data = await _getExternal(
          '/comment/music',
          params: {'id': songId, 'limit': limit},
        );
      } else {
        final (res, _) = await _postWeapi(
          '/weapi/v1/resource/comments/R_SO_4_$songId',
          {'rid': songId, 'limit': limit, 'offset': 0, 'beforeTime': 0},
        );
        data = res;
      }
      final hot = (data['hotComments'] as List? ?? [])
          .whereType<Map>()
          .map((e) => SongComment.fromJson(Map<String, dynamic>.from(e), isHot: true));
      final latest = (data['comments'] as List? ?? [])
          .whereType<Map>()
          .map((e) => SongComment.fromJson(Map<String, dynamic>.from(e), isHot: false));
      return [...hot, ...latest];
    } catch (e) {
      debugPrint('songComments error: $e');
      return const [];
    }
  }

  Future<List<MediaItem>> songDetailsByIds(List<String> ids) async {
    final cleaned = ids
        .map((e) => int.tryParse(e.trim()))
        .whereType<int>()
        .where((id) => id > 0)
        .take(200)
        .toList();
    if (cleaned.isEmpty) return const [];
    try {
      final Map<String, dynamic> data;
      if (_useExternalServer) {
        data = await _getExternal(
          '/song/detail',
          params: {'ids': cleaned.join(',')},
        );
      } else {
        final (res, _) = await _postWeapi(
          '/weapi/v3/song/detail',
          {'c': jsonEncode(cleaned.map((id) => {'id': id}).toList())},
        );
        data = res;
      }
      final songs = data['songs'] as List? ?? [];
      return songs
          .whereType<Map>()
          .map((e) => songFromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (e) {
      debugPrint('songDetailsByIds error: $e');
      return const [];
    }
  }

  // ==================== NetEase Listen Together (一起听) ====================

  Future<Map<String, dynamic>> listenTogetherCreateRoom() async {
    if (_useExternalServer) {
      return _getExternal('/listentogether/room/create', withTimestamp: true);
    }
    final (res, _) = await _postEapi(
      '/api/listen/together/room/create',
      {'refer': 'songplay_more'},
    );
    return res;
  }

  Future<Map<String, dynamic>> listenTogetherAccept({
    required String roomId,
    required String inviterId,
  }) async {
    if (_useExternalServer) {
      return _getExternal(
        '/listentogether/accept',
        params: {'roomId': roomId, 'inviterId': inviterId},
        withTimestamp: true,
      );
    }
    final (res, _) = await _postEapi(
      '/api/listen/together/play/invitation/accept',
      {'refer': 'inbox_invite', 'roomId': roomId, 'inviterId': inviterId},
    );
    return res;
  }

  Future<Map<String, dynamic>> listenTogetherStatus() async {
    if (_useExternalServer) {
      return _getExternal('/listentogether/status', withTimestamp: true);
    }
    final (res, _) = await _postWeapi('/weapi/listen/together/status/get', {});
    return res;
  }

  Future<Map<String, dynamic>> listenTogetherHeartbeat({
    required String roomId,
    required String songId,
    required String playStatus,
    required int progressMs,
  }) async {
    if (_useExternalServer) {
      return _getExternal(
        '/listentogether/heatbeat',
        params: {
          'roomId': roomId,
          'songId': songId,
          'playStatus': playStatus,
          'progress': progressMs,
        },
        withTimestamp: true,
      );
    }
    final (res, _) = await _postEapi(
      '/api/listen/together/heartbeat',
      {
        'roomId': roomId,
        'songId': songId,
        'playStatus': playStatus,
        'progress': progressMs,
      },
    );
    return res;
  }

  Future<Map<String, dynamic>> listenTogetherPlayCommand({
    required String roomId,
    required String commandType,
    required int progressMs,
    required String playStatus,
    required String formerSongId,
    required String targetSongId,
    required int clientSeq,
  }) async {
    final cmdInfo = {
      'commandType': commandType,
      'progress': progressMs,
      'playStatus': playStatus,
      'formerSongId': formerSongId,
      'targetSongId': targetSongId,
      'clientSeq': clientSeq,
    };
    if (_useExternalServer) {
      return _getExternal(
        '/listentogether/play/command',
        params: {
          'roomId': roomId,
          'commandType': commandType,
          'progress': progressMs,
          'playStatus': playStatus,
          'formerSongId': formerSongId,
          'targetSongId': targetSongId,
          'clientSeq': clientSeq,
        },
        withTimestamp: true,
      );
    }
    final (res, _) = await _postEapi(
      '/api/listen/together/play/command/report',
      {'roomId': roomId, 'commandInfo': jsonEncode(cmdInfo)},
    );
    return res;
  }

  Future<Map<String, dynamic>> listenTogetherSyncPlaylist({
    required String roomId,
    required int userId,
    required int version,
    required List<String> songIds,
  }) async {
    if (_useExternalServer) {
      final joined = songIds.join(',');
      return _getExternal(
        '/listentogether/sync/list/command',
        params: {
          'roomId': roomId,
          'commandType': 'REPLACE',
          'userId': userId,
          'version': version,
          'randomList': joined,
          'displayList': joined,
        },
        withTimestamp: true,
      );
    }
    final param = {
      'commandType': 'REPLACE',
      'version': [
        {'userId': userId, 'version': version},
      ],
      'anchorSongId': '',
      'anchorPosition': -1,
      'randomList': songIds,
      'displayList': songIds,
    };
    final (res, _) = await _postEapi(
      '/api/listen/together/sync/list/command/report',
      {'roomId': roomId, 'playlistParam': jsonEncode(param)},
    );
    return res;
  }

  Future<Map<String, dynamic>> listenTogetherGetPlaylist(String roomId) async {
    if (_useExternalServer) {
      return _getExternal(
        '/listentogether/sync/playlist/get',
        params: {'roomId': roomId},
        withTimestamp: true,
      );
    }
    final (res, _) = await _postEapi(
      '/api/listen/together/sync/playlist/get',
      {'roomId': roomId},
    );
    return res;
  }

  Future<Map<String, dynamic>> listenTogetherEnd(String roomId) async {
    if (_useExternalServer) {
      return _getExternal(
        '/listentogether/end',
        params: {'roomId': roomId},
        withTimestamp: true,
      );
    }
    final (res, _) = await _postEapi(
      '/api/listen/together/end/v2',
      {'roomId': roomId},
    );
    return res;
  }

  // ==================== NetEase Official Multi-Person Listen Together ====================

  Future<Map<String, dynamic>> multiListenCreate({
    required String songId,
    bool allowStrangerMatch = false,
  }) async {
    final token = await fetchCheckTokenV3();
    final (res, _) = await _postEapi(
      '/api/listen/together/multi/room/create',
      {
        'type': allowStrangerMatch ? 2 : 1,
        'songId': songId,
        'groupIds': '[]',
        'inviteUids': '[]',
        'checkToken': token,
      },
      checkToken: token,
      useApiEnhancedEapi: true,
    );
    return res;
  }

  Future<Map<String, dynamic>> multiListenMatch({required String songId}) async {
    final token = await fetchCheckTokenV3();
    final (res, _) = await _postEapi(
      '/api/listen/together/multi/match',
      {'songId': songId, 'checkToken': token},
      checkToken: token,
      useApiEnhancedEapi: true,
    );
    return res;
  }

  Future<Map<String, dynamic>> multiListenJoin({
    required String roomId,
    required String inviterUid,
  }) async {
    final token = await fetchCheckTokenV3();
    final (res, _) = await _postEapi(
      '/api/listen/together/multi/match/ack',
      {
        'roomId': roomId,
        'inviterUid': inviterUid,
        'agree': true,
        'checkToken': token,
      },
      checkToken: token,
      useApiEnhancedEapi: true,
    );
    return res;
  }

  Future<Map<String, dynamic>> multiListenStatus() async {
    final (res, _) = await _postEapi(
      '/api/listen/together/multi/match/status/get',
      {},
      useApiEnhancedEapi: true,
    );
    return res;
  }

  Future<Map<String, dynamic>> multiListenHeartbeat(String roomId) async {
    final (res, _) = await _postEapi(
      '/api/listen/together/multi/match/heartbeat',
      {'roomId': roomId},
      useApiEnhancedEapi: true,
    );
    return res;
  }

  Future<Map<String, dynamic>> multiListenUserList(String roomId) async {
    final (res, _) = await _postEapi(
      '/api/listen/together/multi/match/room/user/list',
      {'roomId': roomId, 'page':jsonEncode({'size':100,'cursor':''})},
      useApiEnhancedEapi: true,
    );
    return res;
  }

  Future<Map<String, dynamic>> multiListenQueue(
    String roomId, {
    String cursor = '',
    int size = 30,
  }) async {
    final (res, _) = await _postEapi(
      '/api/listen/together/multi/match/wait/song/list',
      {
        'roomId': roomId,
        'page': jsonEncode({'size': size, 'cursor': cursor}),
      },
      useApiEnhancedEapi: true,
    );
    return res;
  }

  Future<Map<String, dynamic>> multiListenAddSong({
    required String roomId, required String songId,
  }) => _multiSongOperation(roomId, songId, '0', 1);

  Future<Map<String, dynamic>> multiListenUpSong({
    required String roomId, required String songId, required String bizId,
  }) => _multiSongOperation(roomId, songId, bizId, 2);

  Future<Map<String, dynamic>> multiListenNextSong({
    required String roomId, required String songId, required String bizId,
  }) => _multiSongOperation(roomId, songId, bizId, 4);

  Future<Map<String, dynamic>> multiListenRemoveSong({
    required String roomId, required String songId, required String bizId,
  }) => _multiSongOperation(roomId, songId, bizId, 7);

  Future<Map<String, dynamic>> _multiSongOperation(
    String roomId, String songId, String bizId, int operation,
  ) async {
    final token = await fetchCheckTokenV3();
    final (res, _) = await _postEapi(
      '/api/listen/together/multi/match/song/operate',
      {
        'roomId': roomId,
        'songId': songId,
        'bizId': bizId,
        'operate': operation,
        'checkToken': token,
      },
      checkToken: token,
      useApiEnhancedEapi: true,
    );
    return res;
  }

  Future<Map<String, dynamic>> multiListenLeave(String roomId) async {
    final (res, _) = await _postEapi(
      '/api/listen/together/multi/match/exit',
      {'roomId': roomId, 'exitType': 'NORMAL_END'},
      useApiEnhancedEapi: true,
    );
    return res;
  }

  Future<Map<String, dynamic>> multiListenChatHistory(String roomId) async {
    final (res, _) = await _postEapi(
      '/api/listen/together/multi/match/msg/history',
      {
        'roomId': roomId,
        'direction': 0,
        'page': jsonEncode({'size': 30}),
      },
      useApiEnhancedEapi: true,
    );
    return res;
  }

  Future<Map<String, dynamic>> multiListenChatSend({
    required String chatRoomId,
    required String roomId,
    required String text,
  }) async {
    final (res, _) = await _postEapi(
      '/api/middle/im/chatroom/send',
      {
        'chatroomId': chatRoomId,
        'msgType': 0,
        'clientExt': jsonEncode({
          'bizType': 'listenTogether',
          'ltType': 'MULTI_MATCH_SONG',
          'roomId': roomId,
        }),
        'msgBody': jsonEncode({'msg': text, 'msgType': 0}),
      },
      useApiEnhancedEapi: true,
    );
    return res;
  }

  /// Scans recent NetEase private messages for Listen Together invitations.
  Future<List<IncomingListenInvite>?>? _inboxRequest;
  Stopwatch? _inboxAge;

  Future<List<IncomingListenInvite>> fetchIncomingListenInvites() async =>
      await checkListenInbox() ?? const [];

  Future<List<IncomingListenInvite>?> checkListenInbox() {
    final pending = _inboxRequest;
    if (pending != null &&
        (_inboxAge == null || _inboxAge!.elapsedMilliseconds < 3000)) {
      return pending;
    }
    final revision = sessionRevision.value;
    _inboxAge = null;
    return _inboxRequest = _loadListenInbox(revision).whenComplete(() {
      if (revision == sessionRevision.value) _inboxAge = Stopwatch()..start();
    });
  }

  Future<List<IncomingListenInvite>?> _loadListenInbox(int revision) async {
    if (!hasCookie) return const [];
    try {
      final uid = (currentUser ?? await fetchUserAccount())?.userId;
      if (revision != sessionRevision.value || uid == null || uid <= 0) {
        return null;
      }
      final Map<String, dynamic> data;
      if (_useExternalServer) {
        data = await _getExternal(
          '/msg/private',
          params: {'limit': 25, 'offset': 0},
          withTimestamp: true,
        );
      } else {
        final (res, _) = await _postWeapi('/weapi/msg/private/users', {
          'offset': 0,
          'limit': 25,
          'total': 'true',
        });
        data = res;
      }
      if (revision != sessionRevision.value ||
          !hasCookie ||
          currentUser?.userId != uid ||
          data["msgs"] is! List) {
        return null;
      }
      final invites = await resolveIncomingListenInvites(
        data['msgs'],
        uid,
        (peerUid) async {
          if (revision != sessionRevision.value ||
              !hasCookie ||
              currentUser?.userId != uid) {
            return null;
          }
          final history = await privateMessageHistory(peerUid, limit: 10);
          if (revision != sessionRevision.value ||
              !hasCookie ||
              currentUser?.userId != uid) {
            return null;
          }
          return history['code'] == 200 ? history['msgs'] : null;
        },
      );
      if (revision != sessionRevision.value ||
          !hasCookie ||
          currentUser?.userId != uid) {
        return null;
      }
      return invites;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> _catalog(
    String route,
    String path,
    Map<String, dynamic> params,
  ) async {
    final data = _useExternalServer
        ? await _getExternal(route, params: params)
        : (await _postWeapi(path, params)).$1;
    if (data['code'] == -462) throw const CatalogVerificationRequired();
    if (data['code'] != 200) throw StateError('无法加载作品');
    return data;
  }

  Future<({List<MediaItem> songs, bool more})> artistSongs(
    int id,
    int offset,
  ) async {
    final params = {
      'id': id,
      'limit': 50,
      'offset': offset,
      'order': 'hot',
      'private_cloud': true,
      'work_type': 1,
    };
    final data = _useExternalServer
        ? await _getExternal('/artist/songs', params: params)
        : (await _postEapi('/api/v1/artist/songs', params)).$1;
    if (data['code'] == -462) throw const CatalogVerificationRequired();
    final rawSongs = data['songs'];
    if (rawSongs is! List) throw StateError('无法加载歌曲');
    final songs = rawSongs
        .whereType<Map>()
        .map((s) => songFromJson(Map<String, dynamic>.from(s)))
        .where((s) => s.id.isNotEmpty)
        .toList();
    return (
      songs: songs,
      more:
          data['more'] == true ||
          offset + songs.length < ((data['total'] as num?)?.toInt() ?? 0),
    );
  }

  Future<ArtistBrief> artistProfile(int id) async {
    final data = await _catalog('/artists', '/weapi/v1/artist/$id', {'id': id});
    final artist = data['artist'];
    if (artist is! Map) throw StateError('未找到该歌手信息');
    return ArtistBrief.fromJson(Map<String, dynamic>.from(artist));
  }

  Future<({List<AlbumBrief> albums, bool more})> artistAlbums(
    int id,
    int offset,
  ) async {
    final data = await _catalog('/artist/album', '/weapi/artist/albums/$id', {
      'id': id,
      'offset': offset,
      'limit': 30,
      'total': true,
    });
    final rawAlbums = data['hotAlbums'] as List? ?? const [];
    return (
      albums: rawAlbums
          .whereType<Map>()
          .map((a) => AlbumBrief.fromJson(a))
          .where((a) => a.id > 0)
          .toList(),
      more: data['more'] == true,
    );
  }

  Future<({AlbumBrief album, List<MediaItem> songs})> albumDetails(
    int id,
  ) async {
    final data = await _catalog('/album', '/weapi/v1/album/$id', {'id': id});
    final rawAlbum = data['album'];
    if (rawAlbum is! Map) throw StateError('未找到该专辑信息');
    final albumMap = Map<String, dynamic>.from(rawAlbum);
    final album = AlbumBrief.fromJson(albumMap);
    final rawSongs = data['songs'] as List? ?? const [];
    return (
      album: album,
      songs: rawSongs
          .whereType<Map>()
          .map((s) => songFromJson({...Map<String, dynamic>.from(s), 'al': albumMap}))
          .where((s) => s.id.isNotEmpty)
          .toList(),
    );
  }

  Future<String> mvUrl(int id) async {
    final data = await _catalog('/mv/url', '/weapi/song/enhance/play/mv/url', {
      'id': id,
      'r': 1080,
    });
    final url = data['data']?['url'] as String?;
    if (url == null || url.isEmpty) throw StateError('暂无可用视频');
    return url.replaceFirst(RegExp(r'^http://'), 'https://');
  }

  /// Converts a `/api/v1/cloud/get` row into a playable [MediaItem], gracefully
  /// falling back to cloud file metadata for unmatched private uploads.
  static MediaItem cloudSongFromJson(Map<String, dynamic> row) {
    final rawSimple = row['simpleSong'];
    final simple = rawSimple is Map
        ? Map<String, dynamic>.from(rawSimple)
        : const <String, dynamic>{};

    final simpleId = (simple['id'] as num?)?.toInt() ?? 0;
    final cloudSongId = (row['songId'] as num?)?.toInt() ?? 0;
    final resolvedId = simpleId > 0 ? simpleId : cloudSongId;

    final fileName = (row['fileName'] ?? '').toString().trim();
    final fallbackTitle = fileName.contains('.')
        ? fileName.substring(0, fileName.lastIndexOf('.')).trim()
        : fileName;
    final simpleName = (simple['name'] ?? '').toString().trim();
    final cloudName = (row['songName'] ?? '').toString().trim();
    final title = simpleName.isNotEmpty
        ? simpleName
        : (cloudName.isNotEmpty ? cloudName : fallbackTitle);

    final rawArtists =
        (simple['ar'] as List? ?? simple['artists'] as List? ?? const []);
    final simpleArtistNames = rawArtists
        .whereType<Map>()
        .map((a) => (a['name'] ?? '').toString().trim())
        .where((n) => n.isNotEmpty && n != '未知')
        .toList();
    final cloudArtist = (row['artist'] ?? '').toString().trim();
    final artist = simpleArtistNames.isNotEmpty
        ? simpleArtistNames.join(' / ')
        : (cloudArtist.isNotEmpty && cloudArtist != '未知'
              ? cloudArtist
              : '云盘音乐');

    final albumMap = (simple['al'] ?? simple['album']) as Map?;
    final simpleAlbumName = (albumMap?['name'] ?? '').toString().trim();
    final cloudAlbumName = (row['album'] ?? '').toString().trim();
    final album = simpleAlbumName.isNotEmpty
        ? simpleAlbumName
        : (cloudAlbumName.isNotEmpty && cloudAlbumName != '未知'
              ? cloudAlbumName
              : '');

    final pic = normalizeMusicImageUrl((albumMap?['picUrl'] ?? '').toString());
    final durationMs =
        (simple['dt'] as num?)?.toInt() ??
        (simple['duration'] as num?)?.toInt() ??
        0;
    final matched = simpleId > 0 && (simpleArtistNames.isNotEmpty || pic.isNotEmpty);

    return MediaItem(
      id: resolvedId > 0 ? '$resolvedId' : '',
      title: title.isNotEmpty ? title : '未命名云盘歌曲',
      artist: artist,
      album: album,
      duration: Duration(milliseconds: durationMs),
      artUri: pic.isEmpty ? null : Uri.tryParse(pic),
      extras: {
        'mv': simple['mv'] ?? simple['mvid'] ?? 0,
        'albumId': albumMap?['id'] ?? 0,
        'credits': jsonEncode(
          rawArtists
              .whereType<Map>()
              .where((a) => (a['id'] as num?) != null && ((a['id'] as num).toInt()) > 0)
              .map((a) => <String, dynamic>{'id': a['id'], 'name': a['name']})
              .toList(),
        ),
        'cloud': true,
        'matched': matched,
        'fileName': fileName,
        'fileSize': (row['fileSize'] as num?)?.toInt() ?? 0,
        'bitrate': (row['bitrate'] as num?)?.toInt() ?? 0,
        'addTime': (row['addTime'] as num?)?.toInt() ?? 0,
      },
    );
  }

  static MediaItem songFromJson(Map<String, dynamic> e) {
    final artists = (e['ar'] as List? ?? e['artists'] as List? ?? [])
        .whereType<Map>()
        .map((a) => (a['name'] ?? '').toString())
        .where((n) => n.isNotEmpty)
        .join(' / ');
    final album = (e['al'] ?? e['album']) as Map?;
    final pic = normalizeMusicImageUrl((album?['picUrl'] ?? '').toString());
    final durationMs =
        (e['dt'] as num?)?.toInt() ?? (e['duration'] as num?)?.toInt() ?? 0;
    final rawId = e['id'];
    return MediaItem(
      id: rawId == null ? '' : '$rawId',
      title: (e['name'] ?? '').toString(),
      artist: artists,
      album: (album?['name'] ?? '').toString(),
      duration: Duration(milliseconds: durationMs),
      artUri: pic.isEmpty ? null : Uri.tryParse(pic),
      extras: {
        'mv': e['mv'] ?? e['mvid'] ?? 0,
        'albumId': album?['id'] ?? 0,
        'credits': jsonEncode(
          ((e['ar'] ?? e['artists'] ?? []) as List)
              .whereType<Map>()
              .map((a) => <String, dynamic>{'id': a['id'], 'name': a['name']})
              .toList(),
        ),
      },
    );
  }

  static List<LyricLine> parseLrc(
    String lrc, {
    String tlyric = '',
    String roman = '',
    String yrc = '',
    String ytrans = '',
    String yroman = '',
  }) {
    final original = _parseRawLrcEntries(lrc);
    final timed = <LyricLine>[];
    if (yrc.isNotEmpty) {
      final header = RegExp(r'^\[(\d+),\d+\]');
      final marker = RegExp(r'\((\d+),(\d+),\d+\)');
      for (final row in const LineSplitter().convert(yrc)) {
        final line = header.firstMatch(row);
        if (line == null) continue;
        final start = int.tryParse(line[1]!);
        if (start == null || start > 86400000) continue;
        final tokens = marker.allMatches(row).toList();
        final words = <LyricWord>[];
        for (int i = 0; i < tokens.length; i++) {
          final m = tokens[i];
          final time = int.tryParse(m[1]!);
          final duration = int.tryParse(m[2]!);
          if (time == null || duration == null || time > 86400000) continue;
          final text = row.substring(
            m.end,
            i + 1 < tokens.length ? tokens[i + 1].start : row.length,
          );
          if (text.isNotEmpty) {
            words.add(LyricWord(time, duration.clamp(1, 60000), text));
          }
        }
        final text = words.map((w) => w.text).join();
        if (text.trim().isNotEmpty) {
          timed.add(
            LyricLine(
              text: text,
              timestamp: Duration(milliseconds: start),
              words: words,
            ),
          );
        }
      }
      timed.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    }
    // Never discard lines just because a partial word track was supplied.
    final enhanced = timed.isNotEmpty;
    final lines = <LyricLine>[...timed];
    if (timed.length < original.length) {
      var i = 0;
      for (final (stamp, text) in original) {
        while (i < timed.length &&
            timed[i].timestamp.inMilliseconds < stamp.inMilliseconds - 350) {
          i++;
        }
        if (i < timed.length &&
            (timed[i].timestamp - stamp).inMilliseconds.abs() <= 350) {
          continue;
        }
        lines.add(LyricLine(text: text, timestamp: stamp));
      }
      if (enhanced) lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    }
    final trans = _parseRawLrcEntries(tlyric);
    final rom = _parseRawLrcEntries(roman);
    final yt = _parseRawLrcEntries(ytrans);
    final yr = _parseRawLrcEntries(yroman);
    String? match(List<(Duration, String)> list, Duration position) {
      if (list.isEmpty) return null;
      var lo = 0, hi = list.length;
      while (lo < hi) {
        final mid = (lo + hi) ~/ 2;
        if (list[mid].$1 <= position) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      int delta(int index) => (list[index].$1 - position).inMilliseconds.abs();
      final index = lo == list.length || (lo > 0 && delta(lo - 1) < delta(lo))
          ? lo - 1
          : lo;
      return delta(index) <= 350 ? list[index].$2 : null;
    }

    return [
      for (final line in lines)
        LyricLine(
          text: line.text,
          timestamp: line.timestamp,
          words: line.words,
          translation:
              (enhanced ? match(yt, line.timestamp) : null) ??
              match(trans, line.timestamp),
          roman:
              (enhanced ? match(yr, line.timestamp) : null) ??
              match(rom, line.timestamp),
        ),
    ];
  }

  static List<(Duration, String)> _parseRawLrcEntries(String raw) {
    if (raw.trim().isEmpty) return const [];
    // Some NetEase uploads use [mm:ss:xx] for both lyrics and translations.
    // Only normalize the fractional separator inside a timestamp.
    final tagRegex = RegExp(r'\[(\d+)[:：](\d+)(?:[.:,：．，](\d+))?\]');
    final entries = <(Duration, String)>[];
    for (final line in const LineSplitter().convert(raw)) {
      final matches = tagRegex.allMatches(line).toList();
      if (matches.isEmpty) continue;
      final text = line.replaceAll(tagRegex, '').trim();
      if (text.isEmpty) continue;
      for (final match in matches) {
        final min = int.tryParse(match.group(1) ?? '0') ?? 0;
        final sec = int.tryParse(match.group(2)!) ?? 0;
        final fraction = match.group(3) ?? '0';
        final ms = (double.parse('0.$fraction') * 1000).round();
        entries.add((
          Duration(minutes: min, seconds: sec, milliseconds: ms),
          text,
        ));
      }
    }
    entries.sort((a, b) => a.$1.compareTo(b.$1));
    return entries;
  }
}
