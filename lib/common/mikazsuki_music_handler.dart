import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:media_kit/media_kit.dart' as mk;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MikazsukiMusicHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  MikazsukiMusicHandler._internal() {
    _useJustAudio = !kIsWeb && (Platform.isAndroid || Platform.isIOS);
    if (_useJustAudio) {
      _jaPlayer = ja.AudioPlayer(
        androidApplyAudioAttributes: true,
        handleAudioSessionActivation: true,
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
  Duration _currentPosition = Duration.zero;
  Duration _currentDuration = Duration.zero;
  Duration _bufferedPosition = Duration.zero;
  int _currentIndex = 0;
  SongPlayInfo? _currentPlayInfo;
  AudioServiceRepeatMode _repeatMode = AudioServiceRepeatMode.all;
  bool _shuffleEnabled = false;
  bool _isSwitching = false;
  // Explicit local controls only. Engine position updates are not commands.
  void Function(String action)? roomControl;
  Future<void> Function()? roomNext;
  Future<void> Function(String id)? roomRequest;
  bool get switchingTrack => _isSwitching;
  void replaceRoomQueue(List<MediaItem> tracks, int index, String title) {
    _currentIndex = index;
    queueTitle.value = title;
    queue.add(tracks);
  }

  bool _isRetrying = false;
  int _retryCount = 0;
  int _playSessionToken = 0;
  bool _resumeAfterInterruption = false;
  AudioSession? _audioSession;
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
        // Enable ffmpeg automatic HTTP/TCP reconnection and generous read-ahead buffer
        platform.setProperty(
          'demuxer-lavf-o',
          'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_on_http_error=4xx,5xx,reconnect_delay_max=5',
        );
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
      _emitState(playing: playing);
    });

    p.processingStateStream.listen((state) {
      if (state == ja.ProcessingState.completed && !_isSwitching) {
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
      if (mapped == AudioProcessingState.ready) {
        _retryCount = 0;
      }
      _emitState(processingState: mapped);
    });

    p.positionStream.listen((position) {
      _currentPosition = position;
      if (!_positionController.isClosed) _positionController.add(position);
      playbackState.add(
        playbackState.value.copyWith(
          updatePosition: position,
          bufferedPosition: _bufferedPosition,
        ),
      );
    });

    p.bufferedPositionStream.listen((buffered) {
      _bufferedPosition = buffered;
    });

    p.durationStream.listen((duration) {
      if (duration != null && duration > Duration.zero) {
        _currentDuration = duration;
        if (!_durationController.isClosed) _durationController.add(duration);
        final current = mediaItem.value;
        if (current != null && current.duration != duration) {
          mediaItem.add(current.copyWith(duration: duration));
        }
      }
    });

    p.playbackEventStream.listen(
      (_) {},
      onError: (Object e, StackTrace st) {
        debugPrint('ExoPlayer/JustAudio playback error: $e');
        _handlePlaybackStreamError(e.toString());
      },
    );
  }

  void _bindMediaKitStreams() {
    final p = _mkPlayer!;
    p.setVolume(_volume);

    p.stream.playing.listen((playing) {
      if (playing) _retryCount = 0;
      _emitState(playing: playing);
    });

    p.stream.buffering.listen((buffering) {
      _emitState(
        processingState: buffering
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
      );
    });

    p.stream.position.listen((position) {
      _currentPosition = position;
      if (!_positionController.isClosed) _positionController.add(position);
      playbackState.add(playbackState.value.copyWith(updatePosition: position));
    });

    p.stream.duration.listen((duration) {
      if (duration > Duration.zero) {
        _currentDuration = duration;
        if (!_durationController.isClosed) _durationController.add(duration);
        final current = mediaItem.value;
        if (current != null && current.duration != duration) {
          mediaItem.add(current.copyWith(duration: duration));
        }
      }
    });

    p.stream.volume.listen((vol) {
      _volume = vol;
      if (!_volumeController.isClosed) _volumeController.add(vol);
    });

    p.stream.completed.listen((completed) {
      if (completed && !_isSwitching) {
        _onTrackCompleted();
      }
    });

    p.stream.error.listen((err) {
      if (err.isNotEmpty) {
        debugPrint('MediaKit error: $err');
        _handlePlaybackStreamError(err);
      }
    });
  }

  Future<void> _handlePlaybackStreamError(String rawError) async {
    if (_isSwitching || _isRetrying) return;
    final list = queue.value;
    if (list.isEmpty || _currentIndex < 0 || _currentIndex >= list.length)
      return;

    if (list[_currentIndex].id.startsWith('file:')) {
      if (!_errorController.isClosed) _errorController.add('无法读取本地音乐，请重新选择文件');
      return;
    }
    final lower = rawError.toLowerCase();
    final isBenignWarning = lower.contains('ffurl_read') && _isCurrentlyPlaying;
    if (isBenignWarning) {
      // Transient libmpv internal log while stream is already recovering
      return;
    }

    if (_retryCount < 2) {
      _retryCount++;
      _isRetrying = true;
      final resumePos = _currentPosition;
      final useFallbackQuality = _retryCount >= 2;
      debugPrint(
        'Auto-recovering playback (attempt $_retryCount, fallbackStandard=$useFallbackQuality)',
      );
      try {
        await Future.delayed(Duration(milliseconds: 350 * _retryCount));
        await _playIndex(
          _currentIndex,
          initialPosition: resumePos,
          autoPlay: true,
          overrideLevel: useFallbackQuality ? 'standard' : null,
          isRetry: true,
        );
      } finally {
        _isRetrying = false;
      }
      return;
    }

    final title = list[_currentIndex].title;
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

  void _flushScrobble({required bool finished}) {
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
      unawaited(
        NeteaseApiService().reportPlayEnd(
          songId: songId,
          playedSeconds: reportSec,
          sourceId: sourceId,
          finished: finished,
        ),
      );
    }
  }

  void _emitState({bool? playing, AudioProcessingState? processingState}) {
    final isPlaying = playing ?? _isCurrentlyPlaying;
    _syncListeningStopwatch(isPlaying);
    final proc = processingState ?? playbackState.value.processingState;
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

  static const _kPrefVolume = 'player_volume';
  static const _kPrefRepeatMode = 'player_repeat_mode';
  static const _kPrefShuffle = 'player_shuffle_enabled';

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _volume = (prefs.getDouble(_kPrefVolume) ?? 80.0).clamp(0.0, 100.0);
    await _applyVolume(_volume);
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
        session.becomingNoisyEventStream.listen((_) {
          if (_isCurrentlyPlaying) {
            pause();
          }
        });

        // Respect Android system audio focus (calls, other media apps, navigation ducking)
        session.interruptionEventStream.listen((event) {
          if (event.begin) {
            switch (event.type) {
              case AudioInterruptionType.duck:
                _applyVolume((_volume * 0.3).clamp(0.0, 100.0));
                break;
              case AudioInterruptionType.pause:
              case AudioInterruptionType.unknown:
                _resumeAfterInterruption = _isCurrentlyPlaying;
                if (_resumeAfterInterruption) {
                  pause();
                }
                break;
            }
          } else {
            switch (event.type) {
              case AudioInterruptionType.duck:
                _applyVolume(_volume);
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
    List<MediaItem> songs, {
    int index = 0,
    String queueName = '',
    bool save = true,
    bool autoPlay = true,
    bool fromRoom = false,
    Duration? position,
  }) async {
    if (songs.isEmpty) return;
    final safeIndex = index.clamp(0, songs.length - 1);
    if (!fromRoom && roomRequest != null) {
      await roomRequest!(songs[safeIndex].id);
      return;
    }
    queueTitle.value = queueName;
    queue.add(List<MediaItem>.from(songs));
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
  }

  Future<void> removeFromQueue(int index) async {
    final list = List<MediaItem>.from(queue.value);
    if (index < 0 || index >= list.length) return;
    final removedCurrent = index == _currentIndex;
    list.removeAt(index);
    queue.add(list);
    if (list.isEmpty) {
      await stop();
      mediaItem.add(null);
      _currentIndex = 0;
      return;
    }
    if (index < _currentIndex) {
      _currentIndex -= 1;
      _emitState();
    } else if (removedCurrent) {
      final nextIdx = _currentIndex.clamp(0, list.length - 1);
      await _playIndex(nextIdx);
    }
  }

  Future<void> clearQueue() async {
    await stop();
    queue.add(const []);
    mediaItem.add(null);
    _currentIndex = 0;
    _currentPlayInfo = null;
    if (!_playInfoController.isClosed) _playInfoController.add(null);
  }

  /// Switches audio quality and reloads the current song seamlessly at the same timestamp.
  Future<void> changeAudioLevel(String level) async {
    await NeteaseApiService().setAudioLevel(level);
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

  Future<void> _playIndex(
    int index, {
    Duration? initialPosition,
    bool autoPlay = true,
    String? overrideLevel,
    bool isRetry = false,
  }) async {
    final list = queue.value;
    if (list.isEmpty || index < 0 || index >= list.length) return;

    if (!isRetry) {
      _flushScrobble(finished: false);
    }

    final token = ++_playSessionToken;
    _isSwitching = true;
    if (!isRetry) _retryCount = 0;
    _currentIndex = index;
    final target = list[index];
    if (!isRetry) {
      _scrobbleSongId = target.id.startsWith('file:') ? '' : target.id;
      _scrobbleSourceId = _currentSourceId();
      _startPlayReported = false;
      _listenStopwatch.reset();
    }
    mediaItem.add(target);
    _currentPosition = initialPosition ?? Duration.zero;
    _currentDuration = target.duration ?? Duration.zero;
    _bufferedPosition = Duration.zero;
    if (!_positionController.isClosed)
      _positionController.add(_currentPosition);
    if (!_durationController.isClosed)
      _durationController.add(_currentDuration);
    _emitState(playing: false, processingState: AudioProcessingState.loading);

    // Fetch local cached artwork in parallel on Android/iOS so lock screen never hits 403
    unawaited(_cacheAndAttachLocalArtwork(target, token));

    try {
      final local = target.id.startsWith('file:');
      final info = local
          ? SongPlayInfo(url: target.id, type: '本地')
          : await NeteaseApiService().songPlayInfo(
              target.id,
              level: overrideLevel,
            );
      if (token != _playSessionToken) return;

      _currentPlayInfo = info;
      if (!_playInfoController.isClosed) _playInfoController.add(info);
      if (info.url.isEmpty) {
        _emitState(playing: false, processingState: AudioProcessingState.idle);
        if (!_errorController.isClosed) {
          _errorController.add('无法获取《${target.title}》播放链接（可能为 VIP 歌曲或暂无版权）');
        }
        return;
      }

      if (autoPlay) {
        try {
          await _audioSession?.setActive(true);
        } catch (_) {}
      }

      if (_useJustAudio) {
        final p = _jaPlayer!;
        if (!autoPlay) await p.pause();
        await p.setAudioSource(
          ja.AudioSource.uri(
            Uri.parse(info.url),
            headers: local ? null : kNeteaseMediaHeaders,
            tag: target,
          ),
          initialPosition: initialPosition,
        );
        if (token != _playSessionToken) return;
        if (autoPlay) {
          // Do not await p.play() because just_audio's play() future completes only when playback stops/pauses
          unawaited(p.play());
        }
      } else {
        final p = _mkPlayer!;
        await p.open(
          mk.Media(info.url, httpHeaders: local ? null : kNeteaseMediaHeaders),
          play: autoPlay,
        );
        if (token != _playSessionToken) return;
        if (initialPosition != null && initialPosition > Duration.zero) {
          await Future.delayed(const Duration(milliseconds: 120));
          if (token != _playSessionToken) return;
          await p.seek(initialPosition);
        }
      }
      _emitState(
        playing: autoPlay,
        processingState: AudioProcessingState.ready,
      );
      if (overrideLevel == null || isRetry) roomControl?.call('GOTO');
    } catch (e) {
      if (token != _playSessionToken) return;
      debugPrint('_playIndex error: $e');
      if (!isRetry &&
          overrideLevel != 'standard' &&
          !target.id.startsWith('file:')) {
        // Silent fallback to standard quality once before notifying user
        await _playIndex(
          index,
          initialPosition: initialPosition,
          autoPlay: autoPlay,
          overrideLevel: 'standard',
          isRetry: true,
        );
        return;
      }
      _emitState(playing: false, processingState: AudioProcessingState.idle);
      if (!_errorController.isClosed) {
        _errorController.add(
          target.id.startsWith('file:')
              ? '无法读取本地音乐，请重新选择文件'
              : '无法播放《${target.title}》，请检查网络连接后重试',
        );
      }
    } finally {
      if (token == _playSessionToken) {
        _isSwitching = false;
      }
    }
  }

  Future<void> _onTrackCompleted() async {
    _flushScrobble(finished: true);
    if (roomNext != null) return;
    final list = queue.value;
    if (list.isEmpty) return;
    if (_repeatMode == AudioServiceRepeatMode.one) {
      final current = list[_currentIndex];
      _scrobbleSongId = current.id.startsWith('file:') ? '' : current.id;
      _scrobbleSourceId = _currentSourceId();
      _startPlayReported = false;
      _listenStopwatch.reset();
      await seek(Duration.zero);
      await play();
      return;
    }
    await skipToNext();
  }

  @override
  Future<void> play() async {
    if (queue.value.isEmpty) return;
    try {
      await _audioSession?.setActive(true);
    } catch (_) {}
    if (playbackState.value.processingState == AudioProcessingState.idle) {
      await _playIndex(_currentIndex);
      return;
    }
    if (_useJustAudio) {
      unawaited(_jaPlayer?.play());
    } else {
      await _mkPlayer?.play();
    }
    roomControl?.call('PLAY');
  }

  @override
  Future<void> pause() async {
    if (_useJustAudio) {
      await _jaPlayer?.pause();
    } else {
      await _mkPlayer?.pause();
    }
    roomControl?.call('PAUSE');
  }

  @override
  Future<void> stop() async {
    _flushScrobble(finished: false);
    if (_useJustAudio) {
      await _jaPlayer?.stop();
    } else {
      await _mkPlayer?.stop();
    }
    _emitState(playing: false, processingState: AudioProcessingState.idle);
  }

  @override
  Future<void> seek(Duration position) async {
    if (_useJustAudio) {
      await _jaPlayer?.seek(position);
    } else {
      await _mkPlayer?.seek(position);
    }
    _currentPosition = position;
    if (!_positionController.isClosed) _positionController.add(position);
    playbackState.add(playbackState.value.copyWith(updatePosition: position));
    roomControl?.call('seek');
  }

  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 100.0);
    _volume = clamped;
    if (!_volumeController.isClosed) _volumeController.add(clamped);
    await _applyVolume(clamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kPrefVolume, clamped);
  }

  Future<void> toggle() async {
    if (_isCurrentlyPlaying) {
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
    final list = queue.value;
    if (list.isEmpty) return;
    int nextIndex;
    if (_shuffleEnabled && list.length > 1) {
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
    if (_shuffleEnabled && list.length > 1) {
      do {
        prevIndex = _random.nextInt(list.length);
      } while (prevIndex == _currentIndex);
    } else {
      prevIndex = (_currentIndex - 1 + list.length) % list.length;
    }
    await _playIndex(prevIndex);
  }

  Future<void> changeLoopMode() async {
    if (_shuffleEnabled) {
      _shuffleEnabled = false;
      _repeatMode = AudioServiceRepeatMode.all;
    } else if (_repeatMode == AudioServiceRepeatMode.all) {
      _repeatMode = AudioServiceRepeatMode.one;
    } else {
      _shuffleEnabled = true;
      _repeatMode = AudioServiceRepeatMode.all;
    }
    _emitState();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kPrefRepeatMode,
      _repeatMode == AudioServiceRepeatMode.one ? 'one' : 'all',
    );
    await prefs.setBool(_kPrefShuffle, _shuffleEnabled);
  }

  Future<void> setShuffleEnabled(bool enabled) async {
    _shuffleEnabled = enabled;
    _emitState();
  }

  Future<void> dispose() async {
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
    // Stop playback cleanly without permanently closing singleton stream controllers
    await stop();
    return super.onTaskRemoved();
  }
}
