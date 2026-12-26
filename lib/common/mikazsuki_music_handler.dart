import 'dart:async';
import 'fm_buffer.dart';
import 'dart:io';
import 'dart:math';

import 'audio_fader.dart';
import 'playback_health.dart';
import 'playback_session_store.dart';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/netease_network.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:media_kit/media_kit.dart' as mk;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MikazsukiMusicHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  @visibleForTesting
  MikazsukiMusicHandler.withoutAudio(this._sessionStore)
    : _useJustAudio = false;

  @visibleForTesting
  bool get hasFmBuffer => _fm != null;

  MikazsukiMusicHandler._internal() : _sessionStore = PlaybackSessionStore() {
    _useJustAudio = !kIsWeb && (Platform.isAndroid || Platform.isIOS);
    if (_useJustAudio) {
      _jaPlayer = ja.AudioPlayer(
        // ExoPlayer supports CDN headers directly, without a Dart loopback proxy.
        useProxyForRequestHeaders: !Platform.isAndroid,
        audioLoadConfiguration: const ja.AudioLoadConfiguration(
          androidLoadControl: ja.AndroidLoadControl(
            // Use a wide min/max hysteresis window (25s..90s) instead of
            // just_audio's default min==max==50s, preventing start-stop TCP
            // thrashing on NetEase CDN while buffering Hi-Res / Master FLAC.
            minBufferDuration: Duration(seconds: 25),
            maxBufferDuration: Duration(seconds: 90),
            bufferForPlaybackDuration: Duration(milliseconds: 1200),
            bufferForPlaybackAfterRebufferDuration: Duration(milliseconds: 2500),
            prioritizeTimeOverSizeThresholds: true,
            backBufferDuration: Duration(seconds: 30),
          ),
        ),
        androidApplyAudioAttributes: true,
        // The session listeners below own duck, pause and resume.
        handleInterruptions: false,
        handleAudioSessionActivation: false,
      );
      _bindJustAudioStreams();
    } else {
      _mkPlayer = mk.Player();
      _configureMediaKitNetwork();
      _bindMediaKitStreams();
    }
  }

  static final MikazsukiMusicHandler _instance =
      MikazsukiMusicHandler._internal();
  factory MikazsukiMusicHandler() => _instance;

  late final bool _useJustAudio;
  ja.AudioPlayer? _jaPlayer;
  mk.Player? _mkPlayer;

  final StreamController<double> _volumeController =
      StreamController<double>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _durationController =
      StreamController<Duration>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();
  final StreamController<SongPlayInfo?> _playInfoController =
      StreamController<SongPlayInfo?>.broadcast();

  double _volume = 80.0;
  late final _fade = AudioFader(_applyVolume);
  bool _wantPlay = false;
  int _command = 0;
  Timer? _fadeFallback;
  bool _ending = false;

  void _cancelFade() {
    _fadeFallback?.cancel();
    _fadeFallback = null;
    _ending = false;
    _fade.cancel();
  }

  void _startFade() {
    _fadeFallback?.cancel();
    _fadeFallback = null;
    if (_wantPlay) unawaited(_fade.fade(true));
  }

  void _trackProgress(Duration position) {
    if (_canPersistSession &&
        DateTime.now().difference(_lastSessionSavedAt) >=
            const Duration(seconds: 30)) {
      unawaited(flushPlaybackSession());
    }
    if (!_wantPlay || _isSwitching || !_isCurrentlyPlaying) return;
    if (_fadeFallback != null && position > Duration.zero) _startFade();
    final left = _currentDuration - position;
    if (_fade.enabled &&
        !_ending &&
        left > Duration.zero &&
        left.inMilliseconds <= 320 &&
        _currentDuration.inSeconds >= 2 &&
        roomNext == null) {
      _ending = true;
      unawaited(_fade.fade(false, duration: left));
    }
  }

  Duration _currentPosition = Duration.zero;
  Duration _currentDuration = Duration.zero;
  Duration _bufferedPosition = Duration.zero;
  DateTime _lastPositionAdvanceAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _sourceLoadedAt;
  String? _deferredOpenError;
  int _reloadSeq = 0;
  final ValueNotifier<bool> reloadingNotifier = ValueNotifier<bool>(false);
  DateTime _lastPlaybackStatePositionSync =
      DateTime.fromMillisecondsSinceEpoch(0);
  int _currentIndex = 0;
  SongPlayInfo? _currentPlayInfo;
  AudioServiceRepeatMode _repeatMode = AudioServiceRepeatMode.all;
  bool _shuffleEnabled = false;
  bool _diceEnabled = false;
  bool get diceEnabled => _diceEnabled;
  bool get canRollDice =>
      roomNext == null &&
      roomControl == null &&
      roomRequest == null &&
      _fm == null &&
      queue.value.length > 2 &&
      _currentIndex >= 0 &&
      _currentIndex < queue.value.length;
  bool _isSwitching = false;
  bool _sourceLoaded = false;
  // Explicit local controls only. Engine position updates are not commands.
  void Function(String action)? roomControl;
  Future<void> Function()? roomNext;
  Future<void> Function(String id)? roomRequest;
  bool get switchingTrack => _isSwitching;
  FmBuffer? _fm;
  int _queueEpoch = 0;
  void _endFm() {
    _queueEpoch++;
    _fm?.cancel();
    _fm = null;
  }

  void _startFmBuffer() {
    final api = NeteaseApiService();
    final uid = api.currentUser?.userId;
    _fm = FmBuffer(
      fetch: api.personalFm,
      queue: () => queue.value,
      index: () => _currentIndex,
      append: appendQueue,
      active: () =>
          roomNext == null &&
          roomRequest == null &&
          api.currentUser?.userId == uid,
    );
  }

  Future<bool> startPersonalFm() async {
    final epoch = ++_queueEpoch;
    final api = NeteaseApiService();
    final uid = api.currentUser?.userId;
    final batch = await api.personalFm();
    if (epoch != _queueEpoch || uid != api.currentUser?.userId) return true;
    final ids = <String>{};
    final songs = batch.where((s) => s.id.isNotEmpty && ids.add(s.id)).toList();
    if (songs.isEmpty) return false;
    await updateQueue(songs, queueName: 'personal-fm');
    return true;
  }

  void replaceRoomQueue(List<MediaItem> tracks, int index, String title) {
    _currentIndex = index;
    _endFm();
    queueTitle.value = title;
    final wasDice = _diceEnabled;
    _diceEnabled = false;
    queue.add(tracks);
    if (wasDice) _emitState();
  }

  Object? _activeRecovery;
  bool get _isRetrying => _activeRecovery != null;
  final _health = PlaybackHealth();
  final _clock = Stopwatch()..start();
  Timer? _watchdog;

  void _watchProgress() {
    if (!_wantPlay ||
        _isSwitching ||
        _isRetrying ||
        playbackState.value.processingState == AudioProcessingState.completed ||
        mediaItem.value == null ||
        mediaItem.value!.id.startsWith('file:')) {
      _health.reset();
      return;
    }
    final canReduceQuality =
        _useJustAudio && (_currentPlayInfo?.br ?? 0) > 320000;
    if (_health.stalled(
      _clock.elapsed,
      _currentPosition,
      _bufferedPosition,
      mobileBuffering:
          _useJustAudio &&
          _jaPlayer?.processingState == ja.ProcessingState.buffering,
      canReduceQuality: canReduceQuality,
    )) {
      final reduceQuality = canReduceQuality && _health.frequentUnderruns;
      _health.reset();
      unawaited(
        _handlePlaybackStreamError('stalled', reduceQuality: reduceQuality),
      );
    }
  }

  int _playSessionToken = 0;
  bool _resumeAfterInterruption = false;
  AudioSession? _audioSession;
  StreamSubscription<void>? _noisySub;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  final Random _random = Random();

  // Accurate active-listening duration tracking for NetEase scrobble statistics
  final Stopwatch _listenStopwatch = Stopwatch();
  String _scrobbleSongId = '';
  String _scrobbleSourceId = '';
  bool _startPlayReported = false;

  final Dio _artDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 8),
      headers: kNeteaseMediaHeaders,
    ),
  );

  Stream<double> get volumeStream => _volumeController.stream;
  Stream<Duration> get positionStream => _positionController.stream;
  Stream<Duration> get durationStream => _durationController.stream;
  Stream<String> get errorStream => _errorController.stream;
  Stream<SongPlayInfo?> get playInfoStream => _playInfoController.stream;

  double get currentVolume => _volume;
  Duration get currentPosition => _currentPosition;
  Duration get currentDuration => _currentDuration;
  int get currentIndex => _currentIndex;
  SongPlayInfo? get currentPlayInfo => _currentPlayInfo;

  bool get _isCurrentlyPlaying => _useJustAudio
      ? (_jaPlayer?.playing ?? false)
      : (_mkPlayer?.state.playing ?? false);

  void _configureMediaKitNetwork() {
    try {
      final platform = _mkPlayer?.platform;
      if (platform is mk.NativePlayer) {
        // Enable ffmpeg automatic HTTP/TCP reconnection for transient network/5xx
        // errors, but fail fast on 4xx (e.g. expired 403 CDN URLs) so we can
        // immediately fetch a fresh signed URL instead of looping on a dead link.
        platform.setProperty(
          'demuxer-lavf-o',
          'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_on_http_error=5xx,reconnect_delay_max=4',
        );
        // Bypass system HTTP proxy for direct NetEase CDN streaming
        platform.setProperty('http-proxy', '');
        platform.setProperty('cache', 'yes');
        platform.setProperty('demuxer-max-bytes', '67108864');
        platform.setProperty('demuxer-max-back-bytes', '16777216');
        platform.setProperty('network-timeout', '20');
      }
    } catch (e) {
      debugPrint('MediaKit network config skipped: $e');
    }
  }

  void _bindJustAudioStreams() {
    final p = _jaPlayer!;

    p.playingStream.listen((playing) {
      if (_isSwitching || !_sourceLoaded) return;
      _emitState(playing: playing);
    });

    p.processingStateStream.listen((state) {
      if (_isSwitching || !_sourceLoaded) return;
      if (state == ja.ProcessingState.completed) {
        _onTrackCompleted();
        return;
      }
      final mapped = switch (state) {
        ja.ProcessingState.idle => AudioProcessingState.idle,
        ja.ProcessingState.loading => AudioProcessingState.loading,
        ja.ProcessingState.buffering => AudioProcessingState.buffering,
        ja.ProcessingState.ready => AudioProcessingState.ready,
        ja.ProcessingState.completed => AudioProcessingState.completed,
      };
      _emitState(processingState: mapped);
    });

    p.positionStream.listen((position) {
      // The backend can reset to zero on a network error before errorStream.
      if (_isSwitching ||
          !_sourceLoaded ||
          p.processingState == ja.ProcessingState.idle) {
        return;
      }
      if (position != _currentPosition) {
        _lastPositionAdvanceAt = DateTime.now();
      }
      _trackProgress(position);
      _currentPosition = position;
      if (!_positionController.isClosed) _positionController.add(position);
      _syncPlaybackStatePositionIfDrifted(position);
    });

    p.bufferedPositionStream.listen((buffered) {
      if (_isSwitching || !_sourceLoaded) return;
      _bufferedPosition = buffered;
    });

    p.durationStream.listen((duration) {
      if (_isSwitching || !_sourceLoaded) return;
      if (duration != null && duration > Duration.zero) {
        _currentDuration = duration;
        if (!_durationController.isClosed) _durationController.add(duration);
        final current = mediaItem.value;
        if (current != null && current.duration != duration) {
          mediaItem.add(current.copyWith(duration: duration));
        }
      }
    });

    p.errorStream.listen((error) {
      final msg = error.message ?? 'playback';
      if (_isSwitching && !_sourceLoaded) {
        _deferredOpenError ??= msg;
        return;
      }
      if (!_sourceLoaded) return;
      unawaited(_handlePlaybackStreamError(msg));
    });
  }

  void _bindMediaKitStreams() {
    final p = _mkPlayer!;
    p.stream.audioParams.listen((params) {
      if (params.sampleRate != null && _fadeFallback != null) _startFade();
    });

    p.stream.playing.listen((playing) {
      if (_isSwitching || !_sourceLoaded) return;
      _emitState(playing: playing);
    });

    p.stream.buffering.listen((buffering) {
      if (_isSwitching || !_sourceLoaded) return;
      _emitState(
        processingState: buffering
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
      );
    });

    p.stream.buffer.listen((buffered) {
      if (_isSwitching || !_sourceLoaded) return;
      _bufferedPosition = buffered;
    });

    p.stream.position.listen((position) {
      if (_isSwitching || !_sourceLoaded) return;
      if (position != _currentPosition) {
        _lastPositionAdvanceAt = DateTime.now();
      }
      _trackProgress(position);
      _currentPosition = position;
      if (!_positionController.isClosed) _positionController.add(position);
      _syncPlaybackStatePositionIfDrifted(position);
    });

    p.stream.duration.listen((duration) {
      if (_isSwitching || !_sourceLoaded) return;
      if (duration > Duration.zero) {
        _currentDuration = duration;
        if (!_durationController.isClosed) _durationController.add(duration);
        final current = mediaItem.value;
        if (current != null && current.duration != duration) {
          mediaItem.add(current.copyWith(duration: duration));
        }
      }
    });

    p.stream.completed.listen((completed) {
      if (completed && !_isSwitching && _sourceLoaded) {
        _onTrackCompleted();
      }
    });

    p.stream.error.listen((err) {
      if (err.isEmpty) return;
      debugPrint('MediaKit error: $err');
      if (_isSwitching && !_sourceLoaded) {
        _deferredOpenError ??= err;
        return;
      }
      if (_sourceLoaded) {
        unawaited(_handlePlaybackStreamError(err));
      }
    });
  }

  Future<bool> _waitForConnection(int session, int command) =>
      waitForAudioNetwork(
        stillCurrent: () =>
            _wantPlay && session == _playSessionToken && command == _command,
        connected: () async => (await Connectivity().checkConnectivity()).any(
          (value) => value != ConnectivityResult.none,
        ),
      );

  Future<void> _handlePlaybackStreamError(
    String rawError, {
    bool reduceQuality = false,
  }) async {
    if (!_wantPlay || _isSwitching || _isRetrying) return;
    final list = queue.value;
    if (list.isEmpty || _currentIndex < 0 || _currentIndex >= list.length) {
      return;
    }

    if (list[_currentIndex].id.startsWith('file:')) {
      if (!_errorController.isClosed) _errorController.add('无法读取本地音乐，请重新选择文件');
      return;
    }
    final lower = rawError.toLowerCase();
    final recentlyAdvanced =
        DateTime.now().difference(_lastPositionAdvanceAt) <
        const Duration(seconds: 2);
    final isBenignWarning =
        lower.contains('ffurl_read') &&
        !isFatalMediaError(rawError) &&
        _isCurrentlyPlaying &&
        recentlyAdvanced;
    if (isBenignWarning) {
      // Transient libmpv internal log while stream is actively advancing
      return;
    }

    if (_health.attempts < 2) {
      final recovery = Object();
      _activeRecovery = recovery;
      final interruptedAt = _currentPosition;
      try {
        final session = _playSessionToken;
        final command = _command;
        await Future.delayed(
          Duration(milliseconds: 350 * (_health.attempts + 1)),
        );
        if (!_wantPlay || command != _command || session != _playSessionToken) {
          return;
        }
        if (_useJustAudio && !await _waitForConnection(session, command)) {
          return;
        }
        if (interruptedAt != _currentPosition &&
            (rawError == 'stalled' ||
                (_useJustAudio &&
                    _jaPlayer?.processingState == ja.ProcessingState.ready))) {
          return;
        }
        _health.attempts++;
        final trackId = list[_currentIndex].id;
        if (!trackId.startsWith('file:')) {
          NeteaseApiService().invalidatePlayInfo(trackId);
        }
        await _playIndex(
          _currentIndex,
          initialPosition: _currentPosition,
          autoPlay: true,
          overrideLevel: _health.attempts >= 2 || reduceQuality
              ? 'standard'
              : null,
          isRetry: true,
          forceRefresh: true,
        );
      } finally {
        if (identical(_activeRecovery, recovery)) _activeRecovery = null;
      }
      return;
    }

    _wantPlay = false;
    _sourceLoaded = false;
    _sourceLoadedAt = null;
    _pendingResumePosition = _currentPosition;
    final command = ++_command;
    final title = list[_currentIndex].title;
    _cancelFade();
    await _stopEngineQuietly();
    if (_command != command) return;
    _emitState(playing: false, processingState: AudioProcessingState.idle);
    if (!_errorController.isClosed) {
      _errorController.add('网络波动导致《$title》播放中断，请检查网络或重试');
    }
  }

  String _currentSourceId() {
    final qName = queueTitle.value;
    if (qName.startsWith('playlist-')) {
      return qName.substring('playlist-'.length);
    }
    return '';
  }

  void _syncListeningStopwatch(bool isPlaying) {
    if (_scrobbleSongId.isEmpty) return;
    if (isPlaying) {
      if (!_listenStopwatch.isRunning) {
        _listenStopwatch.start();
      }
      if (!_startPlayReported) {
        _startPlayReported = true;
        unawaited(
          NeteaseApiService().reportStartPlay(
            songId: _scrobbleSongId,
            sourceId: _scrobbleSourceId,
          ),
        );
      }
    } else {
      if (_listenStopwatch.isRunning) {
        _listenStopwatch.stop();
      }
    }
  }

  Future<void> _flushScrobble({required bool finished}) async {
    final songId = _scrobbleSongId;
    final sourceId = _scrobbleSourceId;
    if (songId.isEmpty) return;
    _listenStopwatch.stop();
    final elapsedSec = _listenStopwatch.elapsed.inSeconds;
    final trackDurSec = _currentDuration.inSeconds;
    _listenStopwatch.reset();
    _scrobbleSongId = '';
    _scrobbleSourceId = '';
    _startPlayReported = false;

    final int reportSec;
    if (finished && trackDurSec > 0) {
      // Natural completion: count full track duration if user listened meaningfully
      reportSec = elapsedSec >= 10
          ? (elapsedSec > trackDurSec ? trackDurSec : trackDurSec)
          : elapsedSec;
    } else {
      reportSec = elapsedSec;
    }

    if (reportSec >= 10) {
      await NeteaseApiService().reportPlayEnd(
        songId: songId,
        playedSeconds: reportSec,
        sourceId: sourceId,
        finished: finished,
      );
    }
  }

  /// Flushes any active track listening duration before the app exits.
  /// Bounded by a short timeout so offline shutdown never hangs.
  Future<void> flushScrobbleBeforeExit() async {
    try {
      await _flushScrobble(finished: false).timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  /// Android MediaSession and audio_service extrapolate playback position from
  /// `updatePosition + (now - updateTime) * speed`. Calling `playbackState.add`
  /// on every 16–200ms position tick floods Android Binder IPC / SystemUI /
  /// Fluid Cloud and triggers redundant widget rebuilds. Only resync when the
  /// projected clock actually drifts from the real player position.
  void _syncPlaybackStatePositionIfDrifted(Duration position) {
    final current = playbackState.value;
    if (!current.playing) return;
    final driftMs = (position - current.position).inMilliseconds.abs();
    if (driftMs <= 1500) return;
    final now = DateTime.now();
    if (now.difference(_lastPlaybackStatePositionSync) <
        const Duration(seconds: 3)) {
      return;
    }
    _lastPlaybackStatePositionSync = now;
    playbackState.add(
      current.copyWith(
        updatePosition: position,
        bufferedPosition: _bufferedPosition,
      ),
    );
  }

  void _preloadUpcomingTrackUrl(int sessionToken) {
    if (roomNext != null || _shuffleEnabled || _repeatMode == AudioServiceRepeatMode.one) {
      return;
    }
    final list = queue.value;
    if (list.length < 2 || _currentIndex < 0) return;
    final nextIdx = (_currentIndex + 1) % list.length;
    if (nextIdx == _currentIndex) return;
    final nextSong = list[nextIdx];
    if (nextSong.id.isEmpty || nextSong.id.startsWith('file:')) return;
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (sessionToken != _playSessionToken || !_wantPlay) return;
      unawaited(NeteaseApiService().preloadPlayInfo(nextSong.id));
    });
  }

  void _emitState({bool? playing, AudioProcessingState? processingState}) {
    // While replacing a source, just_audio briefly reports paused/idle.
    // Keep the Android media session active until the transition succeeds or fails.
    final loading = Platform.isAndroid && _isSwitching && _wantPlay;
    final isPlaying = _isSwitching ? loading : playing ?? _isCurrentlyPlaying;
    _syncListeningStopwatch(isPlaying && !_isSwitching);
    final proc = loading
        ? AudioProcessingState.loading
        : processingState ?? playbackState.value.processingState;
    playbackState.add(
      playbackState.value.copyWith(
        playing: isPlaying,
        processingState: proc,
        queueIndex: _currentIndex,
        updatePosition: _currentPosition,
        bufferedPosition: _bufferedPosition,
        repeatMode: _repeatMode,
        shuffleMode: _shuffleEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.play,
          MediaAction.pause,
          MediaAction.playPause,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
          MediaAction.stop,
        },
        androidCompactActionIndices: const [0, 1, 2],
        speed: isPlaying ? 1.0 : 0.0,
        controls: [
          MediaControl.skipToPrevious,
          isPlaying ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
      ),
    );
  }

  static const _kPrefFade = 'player_fade_enabled';
  bool get fadeEnabled => _fade.enabled;

  Future<void> setFadeEnabled(bool enabled) async {
    _fade.enabled = enabled;
    // A disabled end-of-track ramp must not mute the remainder of the song.
    if (!enabled && (_ending || _fadeFallback != null)) {
      _ending = false;
      _startFade();
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kPrefFade, enabled);
  }

  static const _kPrefVolume = 'player_volume';
  static const _kPrefRepeatMode = 'player_repeat_mode';
  static const _kPrefShuffle = 'player_shuffle_enabled';
  static const _kPrefResumeLastSession = 'player_resume_last_session';

  final PlaybackSessionStore _sessionStore;
  bool _resumeLastSession = false;
  Duration? _pendingResumePosition;
  DateTime _lastSessionSavedAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _sessionSaveTimer;

  bool get resumeLastSession => _resumeLastSession;

  bool get _canPersistSession =>
      _resumeLastSession &&
      roomNext == null &&
      roomRequest == null &&
      roomControl == null &&
      queue.value.isNotEmpty;

  Future<void> setResumeLastSession(bool enabled) async {
    _resumeLastSession = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kPrefResumeLastSession, enabled);
    if (enabled) {
      if (_canPersistSession) {
        await flushPlaybackSession();
      }
    } else {
      _sessionSaveTimer?.cancel();
      _sessionSaveTimer = null;
      _pendingResumePosition = null;
      await _sessionStore.clear();
    }
  }

  void _scheduleSessionSave({bool immediate = false}) {
    if (!_canPersistSession) return;
    _sessionSaveTimer?.cancel();
    if (immediate) {
      _sessionSaveTimer = null;
      unawaited(flushPlaybackSession());
      return;
    }
    _sessionSaveTimer = Timer(const Duration(milliseconds: 400), () {
      _sessionSaveTimer = null;
      unawaited(flushPlaybackSession());
    });
  }

  Future<void> flushPlaybackSession() async {
    if (!_canPersistSession) return;
    _sessionSaveTimer?.cancel();
    _sessionSaveTimer = null;
    final list = queue.value;
    if (list.isEmpty) return;
    _lastSessionSavedAt = DateTime.now();
    await _sessionStore.save(
      PlaybackSessionSnapshot(
        queue: list,
        index: _currentIndex.clamp(0, list.length - 1),
        queueName: queueTitle.value,
        position: _currentPosition,
      ),
    );
  }

  Future<void> _restoreLastSession() async {
    final snapshot = await _sessionStore.load();
    if (snapshot == null || snapshot.queue.isEmpty) return;
    if (queue.value.isNotEmpty) return;
    final tracks = List<MediaItem>.from(snapshot.queue);
    _currentIndex = snapshot.index.clamp(0, tracks.length - 1);
    final target = tracks[_currentIndex];
    queueTitle.value = snapshot.queueName;
    _diceEnabled = false;
    queue.add(tracks);
    if (snapshot.queueName == 'personal-fm') _startFmBuffer();
    mediaItem.add(target);
    _currentDuration = target.duration ?? Duration.zero;
    _currentPosition = snapshot.position;
    _pendingResumePosition = snapshot.position > Duration.zero
        ? snapshot.position
        : null;
    if (!_durationController.isClosed) {
      _durationController.add(_currentDuration);
    }
    if (!_positionController.isClosed) {
      _positionController.add(_currentPosition);
    }
  }

  Future<void> init() async {
    _watchdog ??= Timer.periodic(
      const Duration(seconds: 2),
      (_) => _watchProgress(),
    );
    final prefs = await SharedPreferences.getInstance();
    _fade.enabled = prefs.getBool(_kPrefFade) ?? true;
    _resumeLastSession = prefs.getBool(_kPrefResumeLastSession) ?? false;
    _volume = (prefs.getDouble(_kPrefVolume) ?? 80.0).clamp(0.0, 100.0);
    await _fade.setVolume(_volume);
    if (!_volumeController.isClosed) _volumeController.add(_volume);

    final savedRepeat = prefs.getString(_kPrefRepeatMode);
    _repeatMode = savedRepeat == 'one'
        ? AudioServiceRepeatMode.one
        : AudioServiceRepeatMode.all;
    _shuffleEnabled = prefs.getBool(_kPrefShuffle) ?? false;

    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      try {
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration.music());
        _audioSession = session;

        // Auto-pause when headphones/Bluetooth disconnect
        await _noisySub?.cancel();
        _noisySub = session.becomingNoisyEventStream.listen((_) {
          _resumeAfterInterruption = false;
          if (_wantPlay) {
            _pause(immediate: true);
          }
        });

        // Respect Android system audio focus (calls, other media apps, navigation ducking)
        await _interruptionSub?.cancel();
        _interruptionSub = session.interruptionEventStream.listen((event) {
          if (event.begin) {
            switch (event.type) {
              case AudioInterruptionType.duck:
                _fade.duck(true);
                break;
              case AudioInterruptionType.pause:
              case AudioInterruptionType.unknown:
                _resumeAfterInterruption = _resumeAfterInterruption || _wantPlay;
                if (_wantPlay) {
                  _pause(immediate: true);
                }
                break;
            }
          } else {
            switch (event.type) {
              case AudioInterruptionType.duck:
                _fade.duck(false);
                break;
              case AudioInterruptionType.pause:
                if (_resumeAfterInterruption) {
                  _resumeAfterInterruption = false;
                  play();
                }
                break;
              case AudioInterruptionType.unknown:
                _resumeAfterInterruption = false;
                break;
            }
          }
        });
      } catch (e) {
        debugPrint('AudioSession configure error: $e');
      }
    }

    if (_resumeLastSession) {
      await _restoreLastSession();
    }

    _emitState(playing: false, processingState: AudioProcessingState.idle);
  }

  Future<void> _applyVolume(double vol0to100) async {
    final clamped = vol0to100.clamp(0.0, 100.0);
    if (_useJustAudio) {
      await _jaPlayer?.setVolume(clamped / 100.0);
    } else {
      await _mkPlayer?.setVolume(clamped);
    }
  }

  /// Downloads a small 300x300 cover thumbnail with NetEase headers to a local file:// URI
  /// so Android System Media Notification / Lock Screen / Fluid Cloud never hit NetEase CDN 403.
  Future<void> _cacheAndAttachLocalArtwork(
    MediaItem target,
    int sessionToken,
  ) async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    final remoteUrl = target.artUri?.toString() ?? '';
    if (remoteUrl.isEmpty || !remoteUrl.startsWith('http')) return;
    try {
      final cacheDir = await getTemporaryDirectory();
      final artDir = Directory(
        '${cacheDir.path}${Platform.pathSeparator}media_art',
      );
      if (!await artDir.exists()) {
        await artDir.create(recursive: true);
      }
      final file = File(
        '${artDir.path}${Platform.pathSeparator}${target.id}.jpg',
      );
      if (!await file.exists() || await file.length() < 512) {
        final sizedUrl = remoteUrl.contains('param=')
            ? remoteUrl
            : '$remoteUrl?param=600y600';
        await _artDio.download(sizedUrl, file.path);
      }
      if (sessionToken != _playSessionToken) return;
      if (await file.exists() && await file.length() > 512) {
        final cur = mediaItem.value;
        if (cur != null && cur.id == target.id) {
          mediaItem.add(cur.copyWith(artUri: Uri.file(file.path)));
        }
      }
    } catch (e) {
      debugPrint('Local artwork cache skipped: $e');
    }
  }

  @override
  Future<void> updateQueue(
    List<MediaItem> queue, {
    int index = 0,
    String queueName = '',
    bool save = true,
    bool autoPlay = true,
    bool fromRoom = false,
    Duration? position,
  }) async {
    if (queue.isEmpty) return;
    final safeIndex = index.clamp(0, queue.length - 1);
    if (!fromRoom && roomRequest != null) {
      await roomRequest!(queue[safeIndex].id);
      return;
    }
    _endFm();
    if (queueName == 'personal-fm' && !fromRoom) {
      _startFmBuffer();
    }
    queueTitle.value = queueName;
    _diceEnabled = false;
    this.queue.add(List<MediaItem>.from(queue));
    if (!fromRoom && save) {
      _scheduleSessionSave();
    }
    await _playIndex(safeIndex, initialPosition: position, autoPlay: autoPlay);
  }

  Future<void> playAt(int index) async {
    final list = queue.value;
    if (index < 0 || index >= list.length) return;
    if (roomRequest != null) {
      await roomRequest!(list[index].id);
      return;
    }
    await _playIndex(index);
  }

  /// Inserts [song] right after the currently playing track ("Play Next").
  Future<void> insertNext(MediaItem song) async {
    final list = List<MediaItem>.from(queue.value);
    if (list.isEmpty) {
      await updateQueue([song], index: 0, queueName: 'single');
      return;
    }
    final existingIdx = list.indexWhere((e) => e.id == song.id);
    if (existingIdx == _currentIndex) return;
    if (existingIdx != -1) {
      list.removeAt(existingIdx);
      if (existingIdx < _currentIndex) {
        _currentIndex -= 1;
      }
    }
    final insertPos = (_currentIndex + 1).clamp(0, list.length);
    list.insert(insertPos, song);
    queue.add(list);
    _emitState();
    _scheduleSessionSave();
  }

  /// Appends [song] to the end of the current playback queue.
  Future<void> addToQueue(MediaItem song) async {
    final list = List<MediaItem>.from(queue.value);
    if (list.isEmpty) {
      await updateQueue([song], index: 0, queueName: 'single');
      return;
    }
    if (list.any((e) => e.id == song.id)) return;
    list.add(song);
    queue.add(list);
    _emitState();
    _scheduleSessionSave();
  }

  /// Appends multiple [songs] to the end of the current playback queue.
  Future<void> appendQueue(List<MediaItem> songs) async {
    if (songs.isEmpty) return;
    final list = List<MediaItem>.from(queue.value);
    if (list.isEmpty) {
      await updateQueue(songs, index: 0, queueName: 'appended');
      return;
    }
    final existingIds = list.map((e) => e.id).toSet();
    for (final s in songs) {
      if (existingIds.add(s.id)) {
        list.add(s);
      }
    }
    queue.add(list);
    _emitState();
    _scheduleSessionSave();
  }

  /// Reorders the active playback queue while keeping [_currentIndex] tracking the playing song.
  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    final list = List<MediaItem>.from(queue.value);
    if (oldIndex < 0 || oldIndex >= list.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    newIndex = newIndex.clamp(0, list.length - 1);
    if (oldIndex == newIndex) return;

    final moved = list.removeAt(oldIndex);
    list.insert(newIndex, moved);

    if (_currentIndex == oldIndex) {
      _currentIndex = newIndex;
    } else if (oldIndex < _currentIndex && newIndex >= _currentIndex) {
      _currentIndex -= 1;
    } else if (oldIndex > _currentIndex && newIndex <= _currentIndex) {
      _currentIndex += 1;
    }

    queue.add(list);
    _emitState();
    _scheduleSessionSave();
  }

  Future<void> removeFromQueue(int index) async {
    final list = List<MediaItem>.from(queue.value);
    if (index < 0 || index >= list.length) return;
    final removedCurrent = index == _currentIndex;
    final removedBefore = index < _currentIndex;
    list.removeAt(index);
    if (list.isEmpty) return clearQueue();
    if (removedBefore) {
      _currentIndex -= 1;
    }
    queue.add(list);
    unawaited(_fm?.refill());
    if (removedBefore) {
      _emitState();
      _scheduleSessionSave();
    } else if (removedCurrent) {
      final nextIdx = _currentIndex.clamp(0, list.length - 1);
      await _playIndex(nextIdx);
    } else {
      _scheduleSessionSave();
    }
  }

  Future<void> clearQueue() async {
    _endFm();
    _diceEnabled = false;
    queue.add(const []);
    _sessionSaveTimer?.cancel();
    final clearing = _resumeLastSession
        ? _sessionStore.clear()
        : Future<void>.value();
    await stop();
    await clearing;
    if (queue.value.isNotEmpty) return;
    mediaItem.add(null);
    queueTitle.value = '';
    _currentIndex = 0;
    _currentPosition = _currentDuration = _bufferedPosition = Duration.zero;
    if (!_positionController.isClosed) _positionController.add(Duration.zero);
    if (!_durationController.isClosed) _durationController.add(Duration.zero);
    _emitState(playing: false, processingState: AudioProcessingState.idle);
    _currentPlayInfo = null;
    _pendingResumePosition = null;
    if (!_playInfoController.isClosed) _playInfoController.add(null);
  }

  /// Switches audio quality and reloads the current song seamlessly at the same timestamp.
  Future<void> changeAudioLevel(String level, {bool cellular = false}) async {
    final api = NeteaseApiService();
    final song = mediaItem.value?.id;
    final mobile = await api.onCellular();
    final before = api.playbackLevel(mobile);
    if (cellular) {
      await api.setCellularLevel(level);
    } else {
      await api.setAudioLevel(level);
    }
    if (song == null ||
        song.startsWith('file:') ||
        song != mediaItem.value?.id ||
        before == api.playbackLevel(mobile)) {
      return;
    }
    if (queue.value.isNotEmpty && mediaItem.value != null) {
      final resumePos = _currentPosition;
      final wasPlaying = _isCurrentlyPlaying;
      await _playIndex(
        _currentIndex,
        initialPosition: resumePos,
        autoPlay: wasPlaying,
      );
    }
  }

  /// Forces a clean reload of the current track from the current playback
  /// position, invalidating cached CDN URLs and resetting stalled/errored
  /// engine states without disrupting Listen Together room membership.
  Future<bool> reloadCurrent({bool forcePlay = true}) async {
    final list = queue.value;
    if (list.isEmpty || _currentIndex < 0 || _currentIndex >= list.length) {
      return false;
    }
    final target = list[_currentIndex];
    final resumePos = _pendingResumePosition ?? _currentPosition;
    final shouldPlay = forcePlay || _wantPlay || _isCurrentlyPlaying;
    final seq = ++_reloadSeq;
    reloadingNotifier.value = true;
    try {
      if (!target.id.startsWith('file:')) {
        NeteaseApiService().invalidatePlayInfo(target.id);
      }
      _activeRecovery = null;
      _health.reset(newTrack: true);
      await _playIndex(
        _currentIndex,
        initialPosition: resumePos,
        autoPlay: shouldPlay,
        forceRefresh: true,
        isManualReload: true,
      );
      return _sourceLoaded && mediaItem.value?.id == target.id;
    } finally {
      if (seq == _reloadSeq) {
        reloadingNotifier.value = false;
      }
    }
  }

  Future<void> _playIndex(
    int index, {
    Duration? initialPosition,
    bool autoPlay = true,
    String? overrideLevel,
    bool isRetry = false,
    bool forceRefresh = false,
    bool isManualReload = false,
  }) async {
    final list = queue.value;
    if (list.isEmpty || index < 0 || index >= list.length) return;

    if (!isRetry && !isManualReload) {
      _activeRecovery = null;
      _flushScrobble(finished: false);
      if (_canPersistSession) {
        unawaited(flushPlaybackSession());
      }
    }

    final token = ++_playSessionToken;
    ++_command;
    _cancelFade();
    _pendingResumePosition = null;
    _resumeAfterInterruption = false;
    _wantPlay = autoPlay;
    final wasPlaying = _isCurrentlyPlaying;
    _isSwitching = true;
    _sourceLoaded = false;
    _sourceLoadedAt = null;
    _deferredOpenError = null;
    _health.reset(newTrack: !isRetry);
    _currentIndex = index;
    if (autoPlay && !isRetry && !isManualReload) unawaited(_fm?.refill());
    final target = list[index];
    if (!isRetry && !isManualReload) {
      _scrobbleSongId = target.id.startsWith('file:') ? '' : target.id;
      _scrobbleSourceId = _currentSourceId();
      _startPlayReported = false;
      _listenStopwatch.reset();
    }
    _currentPosition = initialPosition ?? Duration.zero;
    _currentDuration = target.duration ?? Duration.zero;
    _bufferedPosition = Duration.zero;
    mediaItem.add(target);
    if (!_positionController.isClosed) {
      _positionController.add(_currentPosition);
    }
    if (!_durationController.isClosed) {
      _durationController.add(_currentDuration);
    }
    _emitState(playing: false, processingState: AudioProcessingState.loading);
    if (!isRetry && !isManualReload) _scheduleSessionSave();

    // Fetch local cached artwork in parallel on Android/iOS so lock screen never hits 403
    unawaited(_cacheAndAttachLocalArtwork(target, token));

    try {
      // Resolve the new URL while the previous song fades out.
      Future<void> finishPrevious() async {
        await _fade.fade(false, duration: wasPlaying ? null : Duration.zero);
        if (token == _playSessionToken && _isCurrentlyPlaying) {
          await _pauseEngine();
        }
      }

      final local = target.id.startsWith('file:');
      final results = await (
        finishPrevious(),
        local
            ? Future.value(SongPlayInfo(url: target.id, type: '本地'))
            : NeteaseApiService()
                  .streamPlayInfo(
                    target.id,
                    level: overrideLevel,
                    forceRefresh: isRetry || forceRefresh,
                  )
                  .timeout(const Duration(seconds: 20)),
      ).wait;
      final info = results.$2;
      if (token != _playSessionToken) return;

      _currentPlayInfo = info;
      if (!_playInfoController.isClosed) _playInfoController.add(info);
      if (info.url.isEmpty) {
        if (isRetry && _isRetrying && _wantPlay && _health.attempts == 1) {
          throw StateError('Empty recovery source');
        }
        await _stopEngineQuietly();
        if (token != _playSessionToken) return;
        _pendingResumePosition = initialPosition;
        _wantPlay = false;
        _emitState(playing: false, processingState: AudioProcessingState.idle);
        if (!_errorController.isClosed) {
          _errorController.add('无法获取《${target.title}》播放链接（可能为 VIP 歌曲或暂无版权）');
        }
        return;
      }

      if (_useJustAudio) {
        final p = _jaPlayer!;

        await p
            .setAudioSource(
              ja.AudioSource.uri(
                Uri.parse(info.url),
                headers: local ? null : kNeteaseMediaHeaders,
                tag: target,
              ),
              initialPosition: initialPosition,
            )
            .timeout(const Duration(seconds: 25));
      } else {
        final p = _mkPlayer!;
        await p
            .open(
              mk.Media(
                info.url,
                httpHeaders: local ? null : kNeteaseMediaHeaders,
                start: (initialPosition != null && initialPosition > Duration.zero)
                    ? initialPosition
                    : null,
              ),
              play: false,
            )
            .timeout(const Duration(seconds: 25));
      }
      if (token != _playSessionToken) return;
      final openError = _deferredOpenError;
      _deferredOpenError = null;
      if (openError != null) {
        throw StateError(openError);
      }
      _sourceLoaded = true;
      _sourceLoadedAt = DateTime.now();
      _isSwitching = false;
      final queuedSeek = _pendingResumePosition;
      _pendingResumePosition = null;
      if (queuedSeek != null) {
        if (_useJustAudio) {
          await _jaPlayer?.seek(queuedSeek);
        } else {
          await _mkPlayer?.seek(queuedSeek);
        }
        if (token != _playSessionToken) return;
        _currentPosition = queuedSeek;
        if (!_positionController.isClosed) {
          _positionController.add(queuedSeek);
        }
      }
      final command = _command;
      if (_wantPlay) await _resumeEngine(newTrack: true);
      if (token != _playSessionToken || command != _command) return;
      _emitState(
        playing: _wantPlay,
        processingState: AudioProcessingState.ready,
      );
      if (_wantPlay && !isRetry && !isManualReload) {
        _preloadUpcomingTrackUrl(token);
      }
      if (!isManualReload && !_isRetrying && (overrideLevel == null || isRetry)) {
        roomControl?.call('GOTO');
      }
    } catch (e) {
      if (token != _playSessionToken) return;
      debugPrint('_playIndex error: $e');
      final isOnline = !target.id.startsWith('file:');
      // First failure with a potentially stale cached URL: refresh at the same
      // quality before downgrading to standard.
      if (!isRetry && !forceRefresh && isOnline) {
        NeteaseApiService().invalidatePlayInfo(target.id);
        await _playIndex(
          _currentIndex,
          initialPosition: initialPosition,
          autoPlay: _wantPlay,
          overrideLevel: overrideLevel,
          isRetry: true,
          forceRefresh: true,
          isManualReload: isManualReload,
        );
        return;
      }
      final recover =
          isRetry && _isRetrying && _wantPlay && _health.attempts == 1;
      if ((!isRetry || recover || isManualReload) &&
          overrideLevel != 'standard' &&
          isOnline) {
        if (recover) {
          _health.attempts++;
          final command = _command;
          await Future<void>.delayed(const Duration(milliseconds: 700));
          if (_useJustAudio && token == _playSessionToken && _wantPlay) {
            await _waitForConnection(token, command);
          }
          if (token != _playSessionToken) return;
          if (!_wantPlay) {
            _pendingResumePosition = initialPosition;
            _emitState(
              playing: false,
              processingState: AudioProcessingState.idle,
            );
            return;
          }
        }
        NeteaseApiService().invalidatePlayInfo(target.id);
        await _playIndex(
          _currentIndex,
          initialPosition: initialPosition,
          autoPlay: _wantPlay,
          overrideLevel: 'standard',
          isRetry: true,
          forceRefresh: true,
          isManualReload: isManualReload,
        );
        return;
      }
      await _stopEngineQuietly();
      if (token != _playSessionToken) return;
      _pendingResumePosition = initialPosition;
      _wantPlay = false;
      _sourceLoadedAt = null;
      _emitState(playing: false, processingState: AudioProcessingState.idle);
      if (!_errorController.isClosed) {
        _errorController.add(
          target.id.startsWith('file:')
              ? '无法读取本地音乐，请重新选择文件'
              : '无法播放《${target.title}》，请点击重载音频或检查网络后重试',
        );
      }
    } finally {
      if (token == _playSessionToken) {
        _isSwitching = false;
      }
    }
  }

  Future<void> _onTrackCompleted() async {
    final list = queue.value;
    final currentTrack =
        (list.isNotEmpty && _currentIndex >= 0 && _currentIndex < list.length)
        ? list[_currentIndex]
        : mediaItem.value;
    if (_wantPlay &&
        currentTrack != null &&
        isPrematureStreamEnd(
          isLocalFile: currentTrack.id.startsWith('file:'),
          position: _currentPosition,
          duration: _currentDuration,
          recoveryAttempts: _health.attempts,
        )) {
      await _handlePlaybackStreamError('premature_eof');
      return;
    }
    _flushScrobble(finished: true);
    if (roomNext != null) {
      // In a multi room, only the server advances the queue. Invalidate any
      // resume still awaiting audio focus before the next heartbeat arrives.
      ++_command;
      _wantPlay = false;
      _cancelFade();
      roomControl?.call('ENDED');
      _emitState(
        playing: false,
        processingState: AudioProcessingState.completed,
      );
      return;
    }
    if (list.isEmpty) return;
    if (_repeatMode == AudioServiceRepeatMode.one) {
      final current = list[_currentIndex];
      _scrobbleSongId = current.id.startsWith('file:') ? '' : current.id;
      _scrobbleSourceId = _currentSourceId();
      _startPlayReported = false;
      _listenStopwatch.reset();
      await seek(Duration.zero);
      await play();
      if (_wantPlay && !_isSwitching) {
        _syncListeningStopwatch(true);
      }
      return;
    }
    await skipToNext();
  }

  Future<void> _resumeEngine({bool newTrack = false}) async {
    if (_useJustAudio) {
      final session = _playSessionToken;
      final command = _command;
      bool granted;
      try {
        granted = await (_audioSession ?? await AudioSession.instance)
            .setActive(true);
      } catch (_) {
        granted = false;
      }
      if (session != _playSessionToken || command != _command || !_wantPlay) {
        return;
      }
      if (!granted) {
        _wantPlay = false;
        _emitState(playing: false, processingState: AudioProcessingState.ready);
        if (!_errorController.isClosed) {
          _errorController.add('暂时无法播放，请在通话或其他音频结束后重试');
        }
        return;
      }
      unawaited(
        _jaPlayer?.play().catchError((Object error) {
          if (session == _playSessionToken && _wantPlay) {
            unawaited(_handlePlaybackStreamError(error.toString()));
          }
        }),
      );
      _startFade();
    } else {
      final p = _mkPlayer!;
      if (_fade.enabled && newTrack && p.state.audioParams.sampleRate == null) {
        // Opening a network stream may return before the decoder has audio.
        _fadeFallback = Timer(const Duration(seconds: 2), _startFade);
      } else {
        _startFade();
      }
      await p.play();
    }
  }

  Future<void> _pauseEngine() async {
    if (_useJustAudio) {
      await _jaPlayer?.pause();
    } else {
      await _mkPlayer?.pause();
    }
  }

  Future<void> _stopEngineQuietly() async {
    try {
      if (_useJustAudio) {
        await _jaPlayer?.stop();
      } else {
        await _mkPlayer?.stop();
      }
    } catch (_) {}
  }

  @override
  Future<void> play() async {
    if (queue.value.isEmpty) return;
    _wantPlay = true;
    if (_isSwitching) {
      _emitState(processingState: AudioProcessingState.loading);
      return;
    }
    final command = ++_command;
    _cancelFade();
    if (playbackState.value.processingState == AudioProcessingState.idle ||
        !_sourceLoaded) {
      final resumePos = _pendingResumePosition;
      _pendingResumePosition = null;
      await _playIndex(
        _currentIndex,
        initialPosition: resumePos,
        forceRefresh: true,
      );
      return;
    }
    final list = queue.value;
    final staleStream =
        _sourceLoadedAt != null &&
        _currentIndex >= 0 &&
        _currentIndex < list.length &&
        !list[_currentIndex].id.startsWith('file:') &&
        DateTime.now().difference(_sourceLoadedAt!) >=
            const Duration(minutes: 5);
    if (staleStream) {
      await _playIndex(
        _currentIndex,
        initialPosition: _currentPosition,
        autoPlay: true,
        forceRefresh: true,
        isManualReload: true,
      );
      return;
    }
    await _resumeEngine();
    if (command == _command && _wantPlay) roomControl?.call('PLAY');
  }

  @override
  Future<void> pause() {
    _resumeAfterInterruption = false;
    return _pause();
  }

  Future<void> _pause({bool immediate = false}) async {
    _wantPlay = false;
    if (_isSwitching && !immediate) {
      _emitState(playing: false, processingState: AudioProcessingState.loading);
      return;
    }
    final command = ++_command;
    _cancelFade();
    if (!immediate && _isCurrentlyPlaying) {
      if (!await _fade.fade(false) || command != _command) return;
    }
    await _pauseEngine();
    if (command != _command) return;
    await _fade.fade(false, duration: Duration.zero);
    if (command == _command) roomControl?.call('PAUSE');
    _scheduleSessionSave(immediate: true);
  }

  @override
  Future<void> stop() async {
    _resumeAfterInterruption = false;
    ++_playSessionToken;
    ++_command;
    _wantPlay = false;
    _isSwitching = false;
    _sourceLoaded = false;
    _sourceLoadedAt = null;
    _deferredOpenError = null;
    _pendingResumePosition = null;
    _cancelFade();
    _flushScrobble(finished: false);
    if (_canPersistSession) {
      unawaited(flushPlaybackSession());
    }
    if (_useJustAudio) {
      await _jaPlayer?.stop();
      if (!_wantPlay) {
        try {
          await _audioSession?.setActive(false);
        } catch (_) {}
      }
    } else {
      await _mkPlayer?.stop();
    }
    if (_wantPlay) return;
    await _fade.fade(false, duration: Duration.zero);
    if (_wantPlay) return;
    _emitState(playing: false, processingState: AudioProcessingState.idle);
  }

  @override
  Future<void> seek(Duration position) async {
    _health.reset();
    final session = _playSessionToken;
    if (_ending && _wantPlay) {
      _ending = false;
      _startFade();
    }
    if ((playbackState.value.processingState == AudioProcessingState.idle ||
            !_sourceLoaded) &&
        queue.value.isNotEmpty) {
      _pendingResumePosition = position;
      _currentPosition = position;
      if (!_positionController.isClosed) _positionController.add(position);
      playbackState.add(playbackState.value.copyWith(updatePosition: position));
      _scheduleSessionSave();
      return;
    }
    if (_useJustAudio) {
      await _jaPlayer?.seek(position);
    } else {
      await _mkPlayer?.seek(position);
    }
    if (session != _playSessionToken) return;
    _currentPosition = position;
    if (!_positionController.isClosed) _positionController.add(position);
    playbackState.add(playbackState.value.copyWith(updatePosition: position));
    _scheduleSessionSave();
    roomControl?.call('seek');
  }

  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 100.0);
    _volume = clamped;
    if (!_volumeController.isClosed) _volumeController.add(clamped);
    await _fade.setVolume(clamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kPrefVolume, clamped);
  }

  Future<void> toggle() async {
    if (_wantPlay) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> skipToNext() async {
    final next = roomNext;
    if (next != null) {
      await next();
      return;
    }
    final fm = _fm;
    if (fm != null && _currentIndex >= queue.value.length - 1) {
      final command = _command;
      await fm.refill();
      if (_fm != fm || command != _command || roomNext != null) return;
      if (_currentIndex >= queue.value.length - 1) {
        await pause();
        if (!_errorController.isClosed) {
          _errorController.add('私人 FM 暂时没有新歌，请稍后点下一首重试');
        }
        return;
      }
    }
    final list = queue.value;
    if (list.isEmpty) return;
    int nextIndex;
    if (_fm == null && _shuffleEnabled && list.length > 1) {
      do {
        nextIndex = _random.nextInt(list.length);
      } while (nextIndex == _currentIndex);
    } else {
      nextIndex = (_currentIndex + 1) % list.length;
    }
    await _playIndex(nextIndex);
  }

  @override
  Future<void> skipToPrevious() async {
    if (roomNext != null) return;
    final list = queue.value;
    if (list.isEmpty) return;
    int prevIndex;
    if (_fm == null && _shuffleEnabled && list.length > 1) {
      do {
        prevIndex = _random.nextInt(list.length);
      } while (prevIndex == _currentIndex);
    } else {
      prevIndex = (_currentIndex - 1 + list.length) % list.length;
    }
    await _playIndex(prevIndex);
  }

  Future<void> rollDice() async {
    if (!canRollDice || switchingTrack) return;
    final songs = queue.value;
    // Shuffle positions so duplicate songs remain separate queue entries.
    final order = List.generate(songs.length, (i) => i);
    final current = order.removeAt(_currentIndex);
    do {
      order.shuffle(_random);
    } while (current == 0 &&
        order.asMap().entries.every((e) => e.value == e.key + 1));
    _currentIndex = 0;
    _diceEnabled = true;
    _shuffleEnabled = false;
    _repeatMode = AudioServiceRepeatMode.all;
    queue.add([songs[current], for (final index in order) songs[index]]);
    _scheduleSessionSave();
    await _saveLoopMode();
  }

  Future<void> changeLoopMode() async {
    if (_shuffleEnabled || _diceEnabled) {
      _diceEnabled = false;
      _shuffleEnabled = false;
      _repeatMode = AudioServiceRepeatMode.all;
    } else if (_repeatMode == AudioServiceRepeatMode.all) {
      _repeatMode = AudioServiceRepeatMode.one;
    } else {
      _shuffleEnabled = true;
      _repeatMode = AudioServiceRepeatMode.all;
    }
    await _saveLoopMode();
  }

  Future<void> _saveLoopMode() async {
    _emitState();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kPrefRepeatMode,
      _repeatMode == AudioServiceRepeatMode.one ? 'one' : 'all',
    );
    await prefs.setBool(_kPrefShuffle, _shuffleEnabled);
  }

  Future<void> setShuffleEnabled(bool enabled) async {
    _diceEnabled = false;
    _shuffleEnabled = enabled;
    _emitState();
  }

  Future<void> dispose() async {
    _sessionSaveTimer?.cancel();
    _sessionSaveTimer = null;
    await flushPlaybackSession();
    _endFm();
    ++_playSessionToken;
    ++_command;
    _wantPlay = false;
    _cancelFade();
    _watchdog?.cancel();
    await _noisySub?.cancel();
    _noisySub = null;
    await _interruptionSub?.cancel();
    _interruptionSub = null;
    _artDio.close(force: true);
    await _jaPlayer?.dispose();
    await _mkPlayer?.dispose();
    if (!_volumeController.isClosed) await _volumeController.close();
    if (!_positionController.isClosed) await _positionController.close();
    if (!_durationController.isClosed) await _durationController.close();
    if (!_errorController.isClosed) await _errorController.close();
    if (!_playInfoController.isClosed) await _playInfoController.close();
  }

  @override
  Future<void> onTaskRemoved() async {
    // Dismissing the activity is not a stop command for an active media session.
    if (Platform.isAndroid &&
        (_isSwitching || _isRetrying ? _wantPlay : _isCurrentlyPlaying)) {
      return;
    }
    await stop();
    await super.onTaskRemoved();
  }
}
