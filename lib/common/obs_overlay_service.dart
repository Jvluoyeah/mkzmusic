import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:mikazsukis_playlist/common/lyric_line.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/netease_network.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ObsOverlayStyle {
  vinyl('vinyl', '旋转黑胶唱片', '黑胶纹理旋转唱片 + 唱针摆臂 + 双语歌词', 680, 220),
  glass('glass', '毛玻璃卡片', '流光毛玻璃圆角卡片 + 封面 + 进度条与双语歌词', 660, 210),
  pill('pill', '极简悬浮条', '紧凑横向胶囊条，适合放在画面角落不遮挡直播内容', 560, 108),
  lyrics('lyrics', '纯双语歌词', '电影字幕式无框双语歌词，柔和描边在任意画面清晰可读', 820, 180),
  neon('neon', '赛博霓虹', '荧光微光边框 + 动态律动条 + 封面与双语歌词', 680, 216);

  final String id;
  final String label;
  final String description;
  final int recommendedWidth;
  final int recommendedHeight;

  const ObsOverlayStyle(
    this.id,
    this.label,
    this.description,
    this.recommendedWidth,
    this.recommendedHeight,
  );

  static ObsOverlayStyle fromId(String? id) => ObsOverlayStyle.values.firstWhere(
        (e) => e.id == id,
        orElse: () => ObsOverlayStyle.vinyl,
      );
}

enum ObsTextAlign {
  left('left', '左对齐'),
  center('center', '居中'),
  right('right', '右对齐');

  final String id;
  final String label;
  const ObsTextAlign(this.id, this.label);

  static ObsTextAlign fromId(String? id) => ObsTextAlign.values.firstWhere(
        (e) => e.id == id,
        orElse: () => ObsTextAlign.left,
      );
}

enum ObsBackgroundMode {
  transparent('transparent', '透明背景'),
  chromaGreen('chroma_green', '绿幕背景'),
  chromaBlue('chroma_blue', '蓝幕背景');

  final String id;
  final String label;
  const ObsBackgroundMode(this.id, this.label);

  static ObsBackgroundMode fromId(String? id) =>
      ObsBackgroundMode.values.firstWhere(
        (e) => e.id == id,
        orElse: () => ObsBackgroundMode.transparent,
      );
}

class ObsOverlaySettings {
  final bool enabled;
  final int port;
  final ObsOverlayStyle style;
  final bool showCover;
  final bool showTranslation;
  final bool showProgress;
  final bool hideWhenPaused;
  final double fontSize;
  final double bgOpacity;
  final ObsTextAlign textAlign;
  final ObsBackgroundMode backgroundMode;
  final String accentHex;

  const ObsOverlaySettings({
    this.enabled = false,
    this.port = 23338,
    this.style = ObsOverlayStyle.vinyl,
    this.showCover = true,
    this.showTranslation = true,
    this.showProgress = true,
    this.hideWhenPaused = false,
    this.fontSize = 20.0,
    this.bgOpacity = 0.78,
    this.textAlign = ObsTextAlign.left,
    this.backgroundMode = ObsBackgroundMode.transparent,
    this.accentHex = '#1ED760',
  });

  ObsOverlaySettings copyWith({
    bool? enabled,
    int? port,
    ObsOverlayStyle? style,
    bool? showCover,
    bool? showTranslation,
    bool? showProgress,
    bool? hideWhenPaused,
    double? fontSize,
    double? bgOpacity,
    ObsTextAlign? textAlign,
    ObsBackgroundMode? backgroundMode,
    String? accentHex,
  }) {
    return ObsOverlaySettings(
      enabled: enabled ?? this.enabled,
      port: port ?? this.port,
      style: style ?? this.style,
      showCover: showCover ?? this.showCover,
      showTranslation: showTranslation ?? this.showTranslation,
      showProgress: showProgress ?? this.showProgress,
      hideWhenPaused: hideWhenPaused ?? this.hideWhenPaused,
      fontSize: fontSize ?? this.fontSize,
      bgOpacity: bgOpacity ?? this.bgOpacity,
      textAlign: textAlign ?? this.textAlign,
      backgroundMode: backgroundMode ?? this.backgroundMode,
      accentHex: accentHex ?? this.accentHex,
    );
  }

  Map<String, dynamic> toClientMap() => {
        'style': style.id,
        'showCover': showCover,
        'showTranslation': showTranslation,
        'showProgress': showProgress,
        'hideWhenPaused': hideWhenPaused,
        'fontSize': fontSize,
        'bgOpacity': bgOpacity,
        'textAlign': textAlign.id,
        'backgroundMode': backgroundMode.id,
        'accentHex': accentHex,
      };
}

class ObsTrackSnapshot {
  final String songId;
  final String title;
  final String artist;
  final String album;
  final String artUrl;
  final int coverRev;
  final bool playing;
  final int positionMs;
  final int durationMs;
  final String lyric;
  final String translation;
  final String nextLyric;

  const ObsTrackSnapshot({
    this.songId = '',
    this.title = '',
    this.artist = '',
    this.album = '',
    this.artUrl = '',
    this.coverRev = 0,
    this.playing = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.lyric = '',
    this.translation = '',
    this.nextLyric = '',
  });

  bool get hasTrack => songId.isNotEmpty || title.isNotEmpty;

  Map<String, dynamic> toClientMap() => {
        'songId': songId,
        'title': title,
        'artist': artist,
        'album': album,
        'hasCover': artUrl.isNotEmpty,
        'coverRev': coverRev,
        'playing': playing,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'lyric': lyric,
        'translation': translation,
        'nextLyric': nextLyric,
      };
}

class ObsOverlayService extends ChangeNotifier {
  ObsOverlayService._internal();
  static final ObsOverlayService _instance = ObsOverlayService._internal();
  factory ObsOverlayService() => _instance;

  static const _kEnabled = 'obs_overlay_enabled';
  static const _kPort = 'obs_overlay_port';
  static const _kStyle = 'obs_overlay_style';
  static const _kShowCover = 'obs_overlay_show_cover';
  static const _kShowTrans = 'obs_overlay_show_translation';
  static const _kShowProgress = 'obs_overlay_show_progress';
  static const _kHidePaused = 'obs_overlay_hide_when_paused';
  static const _kFontSize = 'obs_overlay_font_size';
  static const _kBgOpacity = 'obs_overlay_bg_opacity';
  static const _kTextAlign = 'obs_overlay_text_align';
  static const _kBgMode = 'obs_overlay_bg_mode';
  static const _kAccentHex = 'obs_overlay_accent_hex';

  ObsOverlaySettings _settings = const ObsOverlaySettings();
  ObsTrackSnapshot _track = const ObsTrackSnapshot();
  HttpServer? _server;
  int _boundPort = 0;
  int _serverGen = 0;
  Future<void>? _opQueue;
  String? _lastError;
  bool _initialized = false;
  bool _listeningToHandler = false;

  final List<HttpResponse> _sseClients = [];
  StreamSubscription<MediaItem?>? _mediaSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlaybackState>? _stateSub;

  String _currentSongId = '';
  int _coverRev = 0;
  List<LyricLine> _lyrics = const [];
  DateTime _lastPosPush = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastActiveLyricIdx = -1;

  String _cachedCoverUrl = '';
  Uint8List? _cachedCoverBytes;
  String _cachedCoverMime = 'image/jpeg';

  final Dio _coverDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 6),
      responseType: ResponseType.bytes,
      headers: kNeteaseMediaHeaders,
      validateStatus: (status) => status != null && status < 500,
    ),
  );

  ObsOverlaySettings get settings => _settings;
  ObsTrackSnapshot get track => _track;
  bool get isRunning => _server != null;
  int get activePort => _boundPort > 0 ? _boundPort : _settings.port;
  String? get lastError => _lastError;
  int get connectedClients => _sseClients.length;
  String get overlayUrl => 'http://127.0.0.1:$activePort/';

  bool get isSupported =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  Future<void> init() async {
    if (_initialized || !isSupported) return;
    _initialized = true;
    await _loadSettings();
    if (_settings.enabled) {
      final gen = ++_serverGen;
      await _enqueueServerOp(() => _startServer(gen: gen));
    }
    notifyListeners();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    _settings = ObsOverlaySettings(
      enabled: prefs.getBool(_kEnabled) ?? false,
      port: (prefs.getInt(_kPort) ?? 23338).clamp(1024, 65535),
      style: ObsOverlayStyle.fromId(prefs.getString(_kStyle)),
      showCover: prefs.getBool(_kShowCover) ?? true,
      showTranslation: prefs.getBool(_kShowTrans) ?? true,
      showProgress: prefs.getBool(_kShowProgress) ?? true,
      hideWhenPaused: prefs.getBool(_kHidePaused) ?? false,
      fontSize: (prefs.getDouble(_kFontSize) ?? 20.0).clamp(14.0, 34.0),
      bgOpacity: (prefs.getDouble(_kBgOpacity) ?? 0.78).clamp(0.0, 1.0),
      textAlign: ObsTextAlign.fromId(prefs.getString(_kTextAlign)),
      backgroundMode: ObsBackgroundMode.fromId(prefs.getString(_kBgMode)),
      accentHex: prefs.getString(_kAccentHex) ?? '#1ED760',
    );
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kEnabled, _settings.enabled);
    await prefs.setInt(_kPort, _settings.port);
    await prefs.setString(_kStyle, _settings.style.id);
    await prefs.setBool(_kShowCover, _settings.showCover);
    await prefs.setBool(_kShowTrans, _settings.showTranslation);
    await prefs.setBool(_kShowProgress, _settings.showProgress);
    await prefs.setBool(_kHidePaused, _settings.hideWhenPaused);
    await prefs.setDouble(_kFontSize, _settings.fontSize);
    await prefs.setDouble(_kBgOpacity, _settings.bgOpacity);
    await prefs.setString(_kTextAlign, _settings.textAlign.id);
    await prefs.setString(_kBgMode, _settings.backgroundMode.id);
    await prefs.setString(_kAccentHex, _settings.accentHex);
  }

  Future<T> _enqueueServerOp<T>(Future<T> Function() action) {
    final prev = _opQueue;
    final completer = Completer<T>();
    Future<void> run() async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    }

    late final Future<void> next;
    next = (prev == null ? run() : prev.whenComplete(run)).whenComplete(() {
      if (identical(_opQueue, next)) {
        _opQueue = null;
      }
    });
    _opQueue = next;
    return completer.future;
  }

  Future<bool> updateSettings(ObsOverlaySettings next) async {
    final gen = ++_serverGen;
    _settings = next.copyWith(
      port: next.port.clamp(1024, 65535),
      fontSize: next.fontSize.clamp(14.0, 34.0),
      bgOpacity: next.bgOpacity.clamp(0.0, 1.0),
    );
    _lastError = null;
    final targetSettings = _settings;
    await _saveSettings();

    if (!isSupported) {
      notifyListeners();
      return false;
    }

    final needsServerOp = targetSettings.enabled
        ? (_server == null || _boundPort != targetSettings.port || _opQueue != null)
        : (_server != null || _opQueue != null);

    var ok = true;
    if (needsServerOp) {
      ok = await _enqueueServerOp<bool>(() async {
        if (gen != _serverGen) return false;
        if (targetSettings.enabled) {
          if (_server == null || _boundPort != targetSettings.port) {
            await _stopServer();
            if (gen != _serverGen) return false;
            final started = await _startServer(
              gen: gen,
              portOverride: targetSettings.port,
            );
            if (!started && gen == _serverGen) {
              _settings = _settings.copyWith(enabled: false);
              await _saveSettings();
            }
            return started;
          }
          return true;
        } else {
          if (_server != null) {
            await _stopServer();
          }
          return true;
        }
      });
    }

    if (gen == _serverGen) {
      _broadcastState();
      notifyListeners();
    }
    return ok;
  }

  Future<bool> setEnabled(bool enabled) =>
      updateSettings(_settings.copyWith(enabled: enabled));

  /// Starts the local loopback HTTP server on [portOverride] (used by tests)
  /// or the configured port.
  Future<bool> startForTest({int portOverride = 0}) {
    final gen = ++_serverGen;
    return _enqueueServerOp<bool>(() async {
      if (gen != _serverGen) return false;
      await _stopServer();
      if (gen != _serverGen) return false;
      return _startServer(
        gen: gen,
        portOverride: portOverride,
        attachHandler: false,
      );
    });
  }

  Future<void> stop() {
    ++_serverGen;
    if (_opQueue == null &&
        _server == null &&
        !_listeningToHandler &&
        _sseClients.isEmpty) {
      notifyListeners();
      return Future.value();
    }
    return _enqueueServerOp<void>(() async {
      await _stopServer();
      notifyListeners();
    });
  }

  /// Directly updates track state (useful for unit/integration tests).
  void updateTrackForTest(ObsTrackSnapshot snapshot) {
    _track = snapshot;
    _broadcastState();
    notifyListeners();
  }

  Future<bool> _startServer({
    required int gen,
    int? portOverride,
    bool attachHandler = true,
  }) async {
    if (!isSupported || gen != _serverGen) return false;
    final targetPort = portOverride ?? _settings.port;
    try {
      final server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        targetPort,
        shared: false,
      );
      if (gen != _serverGen) {
        try {
          await server.close(force: true);
        } catch (_) {}
        return false;
      }
      _server = server;
      _boundPort = server.port;
      _lastError = null;
      server.listen(_handleRequest, onError: (_) {});
      if (attachHandler) {
        _attachMusicHandler();
      }
      notifyListeners();
      return true;
    } on SocketException {
      if (gen == _serverGen) {
        _lastError = '端口 $targetPort 已被其他程序占用，请更换端口号后再试';
        notifyListeners();
      }
      return false;
    } catch (_) {
      if (gen == _serverGen) {
        _lastError = '启动 OBS 直播组件失败，请稍后重试';
        notifyListeners();
      }
      return false;
    }
  }

  Future<void> _stopServer() async {
    _detachMusicHandler();
    final srv = _server;
    _server = null;
    _boundPort = 0;
    final clients = List<HttpResponse>.from(_sseClients);
    _sseClients.clear();
    if (srv != null) {
      try {
        await srv.close(force: true).timeout(const Duration(milliseconds: 500));
      } catch (_) {}
    }
    for (final client in clients) {
      try {
        await client.close().timeout(const Duration(milliseconds: 500));
      } catch (_) {}
    }
  }

  void _attachMusicHandler() {
    if (_listeningToHandler) return;
    _listeningToHandler = true;
    final handler = MikazsukiMusicHandler();
    _onMediaChanged(handler.mediaItem.value);
    _mediaSub = handler.mediaItem.listen((item) {
      unawaited(_onMediaChanged(item));
    });
    _posSub = handler.positionStream.listen(_onPositionChanged);
    _stateSub = handler.playbackState.listen((_) {
      _syncSnapshot(forceBroadcast: true);
    });
  }

  void _detachMusicHandler() {
    _listeningToHandler = false;
    _currentSongId = '';
    _mediaSub?.cancel();
    _mediaSub = null;
    _posSub?.cancel();
    _posSub = null;
    _stateSub?.cancel();
    _stateSub = null;
  }

  Future<void> _onMediaChanged(MediaItem? item) async {
    if (item == null) {
      _currentSongId = '';
      _lyrics = const [];
      _lastActiveLyricIdx = -1;
      _track = const ObsTrackSnapshot();
      _broadcastState();
      notifyListeners();
      return;
    }
    final changed = item.id != _currentSongId;
    _currentSongId = item.id;
    if (changed) {
      _coverRev++;
      _lyrics = const [];
      _lastActiveLyricIdx = -1;
      _cachedCoverUrl = '';
      _cachedCoverBytes = null;
    }
    _syncSnapshot(forceBroadcast: true);

    if (changed) {
      try {
        final fetched = await NeteaseApiService().songLyric(item.id);
        if (_currentSongId == item.id) {
          _lyrics = fetched;
          _lastActiveLyricIdx = -1;
          _syncSnapshot(forceBroadcast: true);
        }
      } catch (_) {}
    }
  }

  void _onPositionChanged(Duration pos) {
    final activeIdx = _findActiveLyricIndex(_lyrics, pos);
    final now = DateTime.now();
    final lyricChanged = activeIdx != _lastActiveLyricIdx;
    if (!lyricChanged && now.difference(_lastPosPush).inMilliseconds < 250) {
      return;
    }
    _lastPosPush = now;
    _syncSnapshot(position: pos, forceBroadcast: true);
  }

  void _syncSnapshot({Duration? position, bool forceBroadcast = false}) {
    final handler = MikazsukiMusicHandler();
    final item = handler.mediaItem.value;
    if (item == null) {
      if (_track.hasTrack) {
        _track = const ObsTrackSnapshot();
        if (forceBroadcast) _broadcastState();
        notifyListeners();
      }
      return;
    }
    final pos = position ?? handler.currentPosition;
    final dur = handler.currentDuration > Duration.zero
        ? handler.currentDuration
        : (item.duration ?? Duration.zero);
    final playing = handler.playbackState.value.playing;

    String lyric = '';
    String translation = '';
    String nextLyric = '';
    if (_lyrics.isNotEmpty) {
      final idx = _findActiveLyricIndex(_lyrics, pos);
      _lastActiveLyricIdx = idx;
      final cur = _lyrics[idx];
      lyric = cur.text.trim();
      translation = cur.translation?.trim() ?? '';
      if (idx + 1 < _lyrics.length) {
        nextLyric = _lyrics[idx + 1].text.trim();
      }
    }

    _track = ObsTrackSnapshot(
      songId: item.id,
      title: item.title,
      artist: item.artist ?? '',
      album: item.album ?? '',
      artUrl: item.artUri?.toString() ?? '',
      coverRev: _coverRev,
      playing: playing,
      positionMs: pos.inMilliseconds,
      durationMs: dur.inMilliseconds,
      lyric: lyric,
      translation: translation,
      nextLyric: nextLyric,
    );
    if (forceBroadcast) {
      _broadcastState();
    }
    notifyListeners();
  }

  static int _findActiveLyricIndex(List<LyricLine> lyrics, Duration position) {
    if (lyrics.isEmpty) return -1;
    int idx = 0;
    for (int i = lyrics.length - 1; i >= 0; i--) {
      if (position >= lyrics[i].timestamp) {
        idx = i;
        break;
      }
    }
    return idx;
  }

  Map<String, dynamic> buildPayload() => {
        'track': _track.toClientMap(),
        'settings': _settings.toClientMap(),
      };

  void _broadcastState() {
    if (_sseClients.isEmpty) return;
    final frame = 'data: ${jsonEncode(buildPayload())}\n\n';
    final bytes = utf8.encode(frame);
    final dead = <HttpResponse>[];
    for (final client in List<HttpResponse>.from(_sseClients)) {
      try {
        client.add(bytes);
      } catch (_) {
        dead.add(client);
      }
    }
    if (dead.isNotEmpty) {
      for (final d in dead) {
        _sseClients.remove(d);
        try {
          unawaited(d.close().catchError((Object _) {}));
        } catch (_) {}
      }
      notifyListeners();
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final path = request.uri.path;
    final res = request.response;
    try {
      res.headers.set('Access-Control-Allow-Origin', '*');
      res.headers.set('Cache-Control', 'no-store, no-cache, must-revalidate');

      if (path == '/' || path == '/index.html') {
        res.headers.contentType = ContentType.html;
        res.write(_buildOverlayHtml());
        await res.close();
        return;
      }

      if (path == '/state') {
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode(buildPayload()));
        await res.close();
        return;
      }

      if (path == '/events') {
        res.statusCode = HttpStatus.ok;
        res.headers.set(
          HttpHeaders.contentTypeHeader,
          'text/event-stream; charset=utf-8',
        );
        res.headers.set(HttpHeaders.connectionHeader, 'keep-alive');
        res.headers.set('X-Accel-Buffering', 'no');
        res.bufferOutput = false;
        _sseClients.add(res);
        notifyListeners();

        try {
          res.add(utf8.encode('data: ${jsonEncode(buildPayload())}\n\n'));
          await res.done;
        } catch (_) {
        } finally {
          _sseClients.remove(res);
          notifyListeners();
        }
        return;
      }

      if (path == '/cover') {
        await _serveCover(res);
        return;
      }

      res.statusCode = HttpStatus.notFound;
      res.write('Not Found');
      await res.close();
    } catch (_) {}
  }

  Future<void> _serveCover(HttpResponse res) async {
    final rawUrl = _track.artUrl.trim();
    if (rawUrl.isEmpty) {
      res.statusCode = HttpStatus.notFound;
      try {
        await res.close();
      } catch (_) {}
      return;
    }

    Uint8List? bytes;
    String mime = 'image/jpeg';

    if (rawUrl == _cachedCoverUrl && _cachedCoverBytes != null) {
      bytes = _cachedCoverBytes;
      mime = _cachedCoverMime;
    } else {
      try {
        if (rawUrl.startsWith('file://')) {
          final file = File(Uri.parse(rawUrl).toFilePath());
          if (await file.exists()) {
            bytes = await file.readAsBytes();
            final lower = file.path.toLowerCase();
            mime = lower.endsWith('.png')
                ? 'image/png'
                : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
            _cachedCoverUrl = rawUrl;
            _cachedCoverBytes = bytes;
            _cachedCoverMime = mime;
          }
        } else {
          final resolved = normalizeMusicImageUrl(
            rawUrl,
            pWidth: 400,
            pHeight: 400,
          );
          final response = await _coverDio.get<List<int>>(resolved);
          final body = response.data;
          if (response.statusCode == 200 && body != null && body.isNotEmpty) {
            bytes = Uint8List.fromList(body);
            mime =
                response.headers.value(HttpHeaders.contentTypeHeader) ??
                'image/jpeg';
            _cachedCoverUrl = rawUrl;
            _cachedCoverBytes = bytes;
            _cachedCoverMime = mime;
          }
        }
      } catch (_) {}
    }

    try {
      if (bytes != null) {
        res.headers.set(HttpHeaders.contentTypeHeader, mime);
        res.add(bytes);
      } else {
        res.statusCode = HttpStatus.notFound;
      }
      await res.close();
    } catch (_) {}
  }

  String _buildOverlayHtml() {
    return r'''<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>月律 - OBS 直播组件</title>
<style>
  :root {
    --accent: #1ED760;
    --bg-alpha: 0.78;
    --lyric-size: 20px;
    --align: left;
  }
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body {
    width: 100%;
    height: 100%;
    overflow: hidden;
    background: transparent;
    font-family: "Microsoft YaHei UI", "PingFang SC", "Noto Sans SC", -apple-system, BlinkMacSystemFont, sans-serif;
    color: #ffffff;
    -webkit-font-smoothing: antialiased;
  }
  body.bg-chroma_green { background: #00ff00; }
  body.bg-chroma_blue { background: #0000ff; }

  #root {
    width: 100%;
    height: 100%;
    display: flex;
    align-items: center;
    justify-content: center;
    padding: 14px;
    transition: opacity 0.45s cubic-bezier(0.22, 1, 0.36, 1), transform 0.45s cubic-bezier(0.22, 1, 0.36, 1);
  }
  #root.hidden {
    opacity: 0;
    transform: translateY(10px) scale(0.97);
    pointer-events: none;
  }

  .card {
    position: relative;
    width: 100%;
    max-width: 820px;
    display: flex;
    align-items: center;
    gap: 20px;
    transition: all 0.35s cubic-bezier(0.22, 1, 0.36, 1);
  }
  .align-center .meta, .align-center .lyrics-box { text-align: center; align-items: center; }
  .align-right .meta, .align-right .lyrics-box { text-align: right; align-items: flex-end; }
  .align-right .card { flex-direction: row-reverse; }

  /* Cover containers */
  .cover-wrap {
    position: relative;
    flex-shrink: 0;
    transition: opacity 0.3s ease, transform 0.35s ease;
  }
  .cover-wrap.hide { display: none; }
  .cover-img {
    width: 100%;
    height: 100%;
    object-fit: cover;
    display: block;
    background: rgba(255,255,255,0.08);
  }
  .cover-fallback {
    width: 100%;
    height: 100%;
    display: flex;
    align-items: center;
    justify-content: center;
    background: linear-gradient(135deg, rgba(255,255,255,0.16), rgba(255,255,255,0.04));
    font-size: 32px;
    color: rgba(255,255,255,0.7);
  }

  /* Content column */
  .info {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .meta {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .title {
    font-size: 20px;
    font-weight: 800;
    line-height: 1.25;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
    letter-spacing: -0.01em;
    text-shadow: 0 2px 10px rgba(0,0,0,0.45);
  }
  .artist {
    font-size: 13.5px;
    font-weight: 600;
    color: rgba(255,255,255,0.72);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
    text-shadow: 0 1px 6px rgba(0,0,0,0.4);
  }

  /* Progress bar */
  .progress-wrap {
    display: flex;
    align-items: center;
    gap: 8px;
    margin-top: 2px;
  }
  .progress-wrap.hide { display: none; }
  .progress-track {
    flex: 1;
    height: 4px;
    border-radius: 999px;
    background: rgba(255,255,255,0.18);
    overflow: hidden;
  }
  .progress-fill {
    height: 100%;
    width: 0%;
    border-radius: 999px;
    background: var(--accent);
    transition: width 0.25s linear;
  }
  .time {
    font-size: 11px;
    font-variant-numeric: tabular-nums;
    color: rgba(255,255,255,0.65);
  }

  /* Lyrics */
  .lyrics-box {
    display: flex;
    flex-direction: column;
    gap: 3px;
    min-height: calc(var(--lyric-size) * 2.1);
    justify-content: center;
  }
  .lyric-main {
    font-size: var(--lyric-size);
    font-weight: 800;
    line-height: 1.32;
    color: #ffffff;
    text-shadow: 0 2px 12px rgba(0,0,0,0.62);
    transition: opacity 0.24s ease, transform 0.24s ease;
    word-break: break-word;
  }
  .lyric-trans {
    font-size: calc(var(--lyric-size) * 0.72);
    font-weight: 600;
    line-height: 1.3;
    color: rgba(255,255,255,0.76);
    text-shadow: 0 1px 8px rgba(0,0,0,0.58);
    word-break: break-word;
  }
  .lyric-trans.hide { display: none; }
  .lyric-next {
    font-size: calc(var(--lyric-size) * 0.62);
    font-weight: 500;
    color: rgba(255,255,255,0.42);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .lyric-swap {
    animation: lyricIn 0.32s cubic-bezier(0.22, 1, 0.36, 1);
  }
  @keyframes lyricIn {
    from { opacity: 0; transform: translateY(7px); }
    to { opacity: 1; transform: translateY(0); }
  }

  /* ===== STYLE 1: VINYL ===== */
  .style-vinyl .card {
    padding: 18px 24px 18px 20px;
    border-radius: 26px;
    background: rgba(14, 16, 22, var(--bg-alpha));
    backdrop-filter: blur(22px);
    -webkit-backdrop-filter: blur(22px);
    border: 1px solid rgba(255,255,255,0.14);
    box-shadow: 0 14px 36px rgba(0,0,0,0.42);
  }
  .style-vinyl .cover-wrap {
    width: 148px;
    height: 148px;
    border-radius: 50%;
    padding: 24px;
    background:
      radial-gradient(circle at center, rgba(255,255,255,0.16) 0 14%, transparent 15%),
      repeating-radial-gradient(circle at center, #14151a 0px, #14151a 2px, #21232c 3px, #14151a 4px);
    box-shadow: 0 10px 26px rgba(0,0,0,0.55), inset 0 0 0 2px rgba(255,255,255,0.08);
    animation: spin 14s linear infinite;
    animation-play-state: paused;
  }
  .style-vinyl.is-playing .cover-wrap {
    animation-play-state: running;
  }
  .style-vinyl .cover-inner {
    width: 100%;
    height: 100%;
    border-radius: 50%;
    overflow: hidden;
    border: 2px solid rgba(255,255,255,0.18);
    position: relative;
  }
  .style-vinyl .cover-inner::after {
    content: "";
    position: absolute;
    left: 50%;
    top: 50%;
    width: 14px;
    height: 14px;
    transform: translate(-50%, -50%);
    border-radius: 50%;
    background: #12141a;
    border: 2px solid rgba(255,255,255,0.35);
  }
  .tonearm {
    display: none;
  }
  .style-vinyl .tonearm {
    display: block;
    position: absolute;
    top: 10px;
    left: 144px;
    width: 54px;
    height: 6px;
    border-radius: 999px;
    background: linear-gradient(90deg, #e5e7eb, #9ca3af);
    transform-origin: 6px 3px;
    transform: rotate(36deg);
    transition: transform 0.55s cubic-bezier(0.22, 1, 0.36, 1);
    box-shadow: 0 3px 8px rgba(0,0,0,0.45);
    pointer-events: none;
  }
  .style-vinyl.is-playing .tonearm {
    transform: rotate(56deg);
  }
  .style-vinyl .cover-wrap.hide + .tonearm { display: none; }
  @keyframes spin {
    from { transform: rotate(0deg); }
    to { transform: rotate(360deg); }
  }

  /* ===== STYLE 2: GLASS CARD ===== */
  .style-glass .card {
    padding: 18px 22px;
    border-radius: 26px;
    background: rgba(16, 18, 26, var(--bg-alpha));
    backdrop-filter: blur(24px) saturate(140%);
    -webkit-backdrop-filter: blur(24px) saturate(140%);
    border: 1px solid rgba(255,255,255,0.16);
    box-shadow: 0 16px 40px rgba(0,0,0,0.42);
    overflow: hidden;
  }
  .style-glass .card::before {
    content: "";
    position: absolute;
    inset: -30%;
    background: radial-gradient(circle at 18% 35%, var(--accent), transparent 56%);
    opacity: 0.22;
    pointer-events: none;
  }
  .style-glass .cover-wrap {
    width: 132px;
    height: 132px;
    border-radius: 18px;
    overflow: hidden;
    box-shadow: 0 10px 24px rgba(0,0,0,0.45);
  }
  .style-glass .cover-inner { width: 100%; height: 100%; }

  /* ===== STYLE 3: COMPACT PILL ===== */
  .style-pill .card {
    padding: 10px 18px 10px 12px;
    border-radius: 999px;
    background: rgba(14, 16, 22, var(--bg-alpha));
    backdrop-filter: blur(20px);
    -webkit-backdrop-filter: blur(20px);
    border: 1px solid rgba(255,255,255,0.15);
    box-shadow: 0 10px 26px rgba(0,0,0,0.38);
    gap: 14px;
  }
  .style-pill .cover-wrap {
    width: 62px;
    height: 62px;
    border-radius: 50%;
    overflow: hidden;
    border: 2px solid var(--accent);
    animation: spin 18s linear infinite;
    animation-play-state: paused;
  }
  .style-pill.is-playing .cover-wrap { animation-play-state: running; }
  .style-pill .cover-inner { width: 100%; height: 100%; }
  .style-pill .info { gap: 3px; }
  .style-pill .meta { flex-direction: row; align-items: baseline; gap: 8px; }
  .style-pill .title { font-size: 15px; }
  .style-pill .artist { font-size: 12px; }
  .style-pill .lyrics-box { min-height: auto; gap: 1px; }
  .style-pill .lyric-main {
    font-size: calc(var(--lyric-size) * 0.82);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .style-pill .lyric-trans {
    font-size: calc(var(--lyric-size) * 0.62);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .style-pill .lyric-next, .style-pill .progress-wrap { display: none; }

  /* ===== STYLE 4: PURE LYRICS ===== */
  .style-lyrics .card {
    flex-direction: column;
    align-items: stretch;
    gap: 10px;
    padding: 8px 14px;
    background: transparent;
  }
  .style-lyrics .cover-wrap {
    width: 34px;
    height: 34px;
    border-radius: 8px;
    overflow: hidden;
    box-shadow: 0 4px 12px rgba(0,0,0,0.45);
  }
  .style-lyrics .cover-inner { width: 100%; height: 100%; }
  .style-lyrics .title {
    font-size: 14px;
    font-weight: 700;
    color: rgba(255,255,255,0.88);
  }
  .style-lyrics .artist { font-size: 12px; }
  .style-lyrics .lyric-main {
    font-size: calc(var(--lyric-size) * 1.25);
    text-shadow:
      0 2px 6px rgba(0,0,0,0.92),
      0 0 18px rgba(0,0,0,0.75),
      1px 1px 0 rgba(0,0,0,0.85),
      -1px -1px 0 rgba(0,0,0,0.85);
  }
  .style-lyrics .lyric-trans {
    font-size: calc(var(--lyric-size) * 0.86);
    text-shadow:
      0 2px 6px rgba(0,0,0,0.9),
      1px 1px 0 rgba(0,0,0,0.8);
  }
  .style-lyrics .progress-wrap { max-width: 280px; }
  .style-lyrics.align-center .progress-wrap { margin: 0 auto; }
  .style-lyrics.align-right .progress-wrap { margin-left: auto; }

  /* ===== STYLE 5: CYBER NEON ===== */
  .style-neon .card {
    padding: 18px 22px;
    border-radius: 22px;
    background: rgba(10, 11, 18, var(--bg-alpha));
    border: 1.5px solid var(--accent);
    box-shadow: 0 0 22px color-mix(in srgb, var(--accent) 42%, transparent), inset 0 0 18px color-mix(in srgb, var(--accent) 14%, transparent);
  }
  .style-neon .cover-wrap {
    width: 128px;
    height: 128px;
    border-radius: 16px;
    overflow: hidden;
    border: 1.5px solid color-mix(in srgb, var(--accent) 75%, white);
    box-shadow: 0 0 18px color-mix(in srgb, var(--accent) 45%, transparent);
  }
  .style-neon .cover-inner { width: 100%; height: 100%; }
  .eq-bars {
    display: none;
    align-items: flex-end;
    gap: 3px;
    height: 16px;
    margin-bottom: 2px;
  }
  .style-neon .eq-bars { display: inline-flex; }
  .eq-bar {
    width: 3px;
    height: 4px;
    border-radius: 2px;
    background: var(--accent);
  }
  .style-neon.is-playing .eq-bar {
    animation: eq 0.9s ease-in-out infinite alternate;
  }
  .style-neon.is-playing .eq-bar:nth-child(2) { animation-delay: 0.15s; animation-duration: 0.72s; }
  .style-neon.is-playing .eq-bar:nth-child(3) { animation-delay: 0.3s; animation-duration: 1.05s; }
  .style-neon.is-playing .eq-bar:nth-child(4) { animation-delay: 0.45s; animation-duration: 0.82s; }
  @keyframes eq {
    from { height: 4px; }
    to { height: 16px; }
  }
</style>
</head>
<body>
  <div id="root" class="style-vinyl align-left">
    <div class="card">
      <div class="cover-wrap" id="coverWrap">
        <div class="cover-inner" id="coverInner">
          <div class="cover-fallback" id="coverFallback">♪</div>
          <img class="cover-img" id="coverImg" alt="" style="display:none" />
        </div>
      </div>
      <div class="tonearm"></div>
      <div class="info">
        <div class="meta">
          <div class="eq-bars" aria-hidden="true">
            <span class="eq-bar"></span><span class="eq-bar"></span>
            <span class="eq-bar"></span><span class="eq-bar"></span>
          </div>
          <div class="title" id="title">等待播放歌曲…</div>
          <div class="artist" id="artist">月律</div>
        </div>
        <div class="lyrics-box">
          <div class="lyric-main" id="lyricMain">播放任意歌曲即可在直播画面同步显示双语歌词</div>
          <div class="lyric-trans" id="lyricTrans"></div>
          <div class="lyric-next" id="lyricNext"></div>
        </div>
        <div class="progress-wrap" id="progressWrap">
          <span class="time" id="posTime">00:00</span>
          <div class="progress-track"><div class="progress-fill" id="progressFill"></div></div>
          <span class="time" id="durTime">00:00</span>
        </div>
      </div>
    </div>
  </div>
<script>
  const root = document.getElementById('root');
  const coverWrap = document.getElementById('coverWrap');
  const coverImg = document.getElementById('coverImg');
  const coverFallback = document.getElementById('coverFallback');
  const titleEl = document.getElementById('title');
  const artistEl = document.getElementById('artist');
  const lyricMain = document.getElementById('lyricMain');
  const lyricTrans = document.getElementById('lyricTrans');
  const lyricNext = document.getElementById('lyricNext');
  const progressWrap = document.getElementById('progressWrap');
  const progressFill = document.getElementById('progressFill');
  const posTime = document.getElementById('posTime');
  const durTime = document.getElementById('durTime');

  let lastCoverKey = '';
  let lastLyricText = '';

  function fmt(ms) {
    const s = Math.max(0, Math.floor((ms || 0) / 1000));
    const m = Math.floor(s / 60);
    const r = s % 60;
    return String(m).padStart(2, '0') + ':' + String(r).padStart(2, '0');
  }

  function applyState(payload) {
    if (!payload) return;
    const t = payload.track || {};
    const s = payload.settings || {};

    document.documentElement.style.setProperty('--accent', s.accentHex || '#1ED760');
    document.documentElement.style.setProperty('--bg-alpha', String(s.bgOpacity ?? 0.78));
    document.documentElement.style.setProperty('--lyric-size', (s.fontSize || 20) + 'px');

    document.body.className = 'bg-' + (s.backgroundMode || 'transparent');
    root.className =
      'style-' + (s.style || 'vinyl') +
      ' align-' + (s.textAlign || 'left') +
      (t.playing ? ' is-playing' : '') +
      (s.hideWhenPaused && !t.playing ? ' hidden' : '');

    coverWrap.classList.toggle('hide', s.showCover === false);
    progressWrap.classList.toggle('hide', s.showProgress === false);

    titleEl.textContent = t.title || '等待播放歌曲…';
    artistEl.textContent = t.artist || "月律";

    const coverKey = (t.songId || '') + ':' + (t.coverRev || 0);
    if (t.hasCover) {
      if (coverKey !== lastCoverKey) {
        lastCoverKey = coverKey;
        coverImg.onload = () => {
          coverImg.style.display = 'block';
          coverFallback.style.display = 'none';
        };
        coverImg.onerror = () => {
          coverImg.style.display = 'none';
          coverFallback.style.display = 'flex';
        };
        coverImg.src = '/cover?rev=' + encodeURIComponent(coverKey);
      }
    } else {
      lastCoverKey = '';
      coverImg.style.display = 'none';
      coverFallback.style.display = 'flex';
    }

    const mainText = t.lyric || (t.title ? t.title : '播放任意歌曲即可在直播画面同步显示双语歌词');
    if (mainText !== lastLyricText) {
      lastLyricText = mainText;
      lyricMain.textContent = mainText;
      lyricMain.classList.remove('lyric-swap');
      void lyricMain.offsetWidth;
      lyricMain.classList.add('lyric-swap');
    }

    const showTrans = s.showTranslation !== false && Boolean(t.translation);
    lyricTrans.textContent = showTrans ? t.translation : '';
    lyricTrans.classList.toggle('hide', !showTrans);

    lyricNext.textContent = t.nextLyric || '';

    const dur = Math.max(0, t.durationMs || 0);
    const pos = Math.max(0, Math.min(dur || 1, t.positionMs || 0));
    progressFill.style.width = dur > 0 ? ((pos / dur) * 100).toFixed(2) + '%' : '0%';
    posTime.textContent = fmt(pos);
    durTime.textContent = fmt(dur);
  }

  function connect() {
    fetch('/state').then(r => r.json()).then(applyState).catch(() => {});
    const es = new EventSource('/events');
    es.onmessage = (ev) => {
      try { applyState(JSON.parse(ev.data)); } catch (_) {}
    };
    es.onerror = () => {
      es.close();
      setTimeout(connect, 2000);
    };
  }
  connect();
</script>
</body>
</html>
''';
  }
}
