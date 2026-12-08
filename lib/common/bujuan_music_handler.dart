import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:bujuan_music/common/netease_api_service.dart';
import 'package:bujuan_music/widgets/cache_image.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:shared_preferences/shared_preferences.dart';

class BujuanMusicHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  BujuanMusicHandler._internal() {
    _bindPlayerStreams();
  }

  static final BujuanMusicHandler _instance = BujuanMusicHandler._internal();
  factory BujuanMusicHandler() => _instance;

  final mk.Player _player = mk.Player();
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
  int _currentIndex = 0;
  SongPlayInfo? _currentPlayInfo;
  AudioServiceRepeatMode _repeatMode = AudioServiceRepeatMode.all;
  bool _shuffleEnabled = false;
  bool _isSwitching = false;
  bool _resumeAfterInterruption = false;
  AudioSession? _audioSession;
  final Random _random = Random();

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

  void _bindPlayerStreams() {
    _player.setVolume(_volume);

    _player.stream.playing.listen((playing) {
      _emitState(playing: playing);
    });

    _player.stream.buffering.listen((buffering) {
      _emitState(
        processingState: buffering
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
      );
    });

    _player.stream.position.listen((position) {
      _currentPosition = position;
      _positionController.add(position);
      playbackState.add(
        playbackState.value.copyWith(updatePosition: position),
      );
    });

    _player.stream.duration.listen((duration) {
      if (duration > Duration.zero) {
        _currentDuration = duration;
        _durationController.add(duration);
        final current = mediaItem.value;
        if (current != null && current.duration != duration) {
          mediaItem.add(current.copyWith(duration: duration));
        }
      }
    });

    _player.stream.volume.listen((vol) {
      _volume = vol;
      _volumeController.add(vol);
    });

    _player.stream.completed.listen((completed) {
      if (completed && !_isSwitching) {
        _onTrackCompleted();
      }
    });

    _player.stream.error.listen((err) {
      if (err.isNotEmpty) {
        debugPrint('MediaKit error: $err');
        _errorController.add('播放出错: $err');
      }
    });
  }

  void _emitState({
    bool? playing,
    AudioProcessingState? processingState,
  }) {
    final isPlaying = playing ?? _player.state.playing;
    final proc = processingState ?? playbackState.value.processingState;
    playbackState.add(
      playbackState.value.copyWith(
        playing: isPlaying,
        processingState: proc,
        queueIndex: _currentIndex,
        updatePosition: _currentPosition,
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
    await _player.setVolume(_volume);
    _volumeController.add(_volume);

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
          if (_player.state.playing) {
            pause();
          }
        });

        // Respect Android system audio focus (phone calls, other media apps, navigation ducking)
        session.interruptionEventStream.listen((event) {
          if (event.begin) {
            switch (event.type) {
              case AudioInterruptionType.duck:
                _player.setVolume((_volume * 0.3).clamp(0.0, 100.0));
                break;
              case AudioInterruptionType.pause:
              case AudioInterruptionType.unknown:
                _resumeAfterInterruption = _player.state.playing;
                if (_resumeAfterInterruption) {
                  pause();
                }
                break;
            }
          } else {
            switch (event.type) {
              case AudioInterruptionType.duck:
                _player.setVolume(_volume);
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

  @override
  Future<void> updateQueue(
    List<MediaItem> songs, {
    int index = 0,
    String queueName = '',
    bool save = true,
    Duration? position,
  }) async {
    if (songs.isEmpty) return;
    final safeIndex = index.clamp(0, songs.length - 1);
    queueTitle.value = queueName;
    queue.add(List<MediaItem>.from(songs));
    await _playIndex(safeIndex, initialPosition: position);
  }

  Future<void> playAt(int index) async {
    final list = queue.value;
    if (index < 0 || index >= list.length) return;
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
      await updateQueue(songs, index: 0, queueName: 'playlist-append');
      return;
    }
    final existing = list.map((e) => e.id).toSet();
    for (final s in songs) {
      if (!existing.contains(s.id)) {
        list.add(s);
        existing.add(s.id);
      }
    }
    queue.add(list);
    _emitState();
  }

  /// Reorders the playback queue without interrupting the currently playing track.
  void reorderQueue(int oldIndex, int newIndex) {
    final list = List<MediaItem>.from(queue.value);
    if (oldIndex < 0 || oldIndex >= list.length) return;
    if (newIndex > oldIndex) {
      newIndex -= 1;
    }
    if (newIndex < 0 || newIndex >= list.length || oldIndex == newIndex) {
      return;
    }

    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);

    if (oldIndex == _currentIndex) {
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
    _playInfoController.add(null);
  }

  /// Switches audio quality and reloads the current song seamlessly at the same timestamp.
  Future<void> changeAudioLevel(String level) async {
    await NeteaseApiService().setAudioLevel(level);
    if (queue.value.isNotEmpty && mediaItem.value != null) {
      final resumePos = _currentPosition;
      final wasPlaying = _player.state.playing;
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
  }) async {
    final list = queue.value;
    if (list.isEmpty || index < 0 || index >= list.length) return;

    _isSwitching = true;
    _currentIndex = index;
    final target = list[index];
    mediaItem.add(target);
    _currentPosition = initialPosition ?? Duration.zero;
    _currentDuration = target.duration ?? Duration.zero;
    _positionController.add(_currentPosition);
    _durationController.add(_currentDuration);
    _emitState(playing: false, processingState: AudioProcessingState.loading);

    try {
      final info = await NeteaseApiService().songPlayInfo(target.id);
      _currentPlayInfo = info;
      _playInfoController.add(info);
      if (info.url.isEmpty) {
        _emitState(playing: false, processingState: AudioProcessingState.idle);
        _errorController.add('无法获取《${target.title}》播放链接（可能为 VIP 歌曲或暂无版权）');
        return;
      }

      if (autoPlay) {
        try {
          await _audioSession?.setActive(true);
        } catch (_) {}
      }
      await _player.open(
        mk.Media(info.url, httpHeaders: kNeteaseMediaHeaders),
        play: autoPlay,
      );
      if (initialPosition != null && initialPosition > Duration.zero) {
        await Future.delayed(const Duration(milliseconds: 120));
        await _player.seek(initialPosition);
      }
      _emitState(playing: autoPlay, processingState: AudioProcessingState.ready);
    } catch (e) {
      debugPrint('_playIndex error: $e');
      _emitState(playing: false, processingState: AudioProcessingState.idle);
      _errorController.add('播放失败: $e');
    } finally {
      _isSwitching = false;
    }
  }

  Future<void> _onTrackCompleted() async {
    final list = queue.value;
    if (list.isEmpty) return;
    if (_repeatMode == AudioServiceRepeatMode.one) {
      await _player.seek(Duration.zero);
      await _player.play();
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
    await _player.play();
  }

  @override
  Future<void> pause() async {
    await _player.pause();
  }

  @override
  Future<void> stop() async {
    await _player.stop();
    _emitState(playing: false, processingState: AudioProcessingState.idle);
  }

  @override
  Future<void> seek(Duration position) async {
    await _player.seek(position);
    _currentPosition = position;
    _positionController.add(position);
    playbackState.add(playbackState.value.copyWith(updatePosition: position));
  }

  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 100.0);
    _volume = clamped;
    _volumeController.add(clamped);
    await _player.setVolume(clamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kPrefVolume, clamped);
  }

  Future<void> toggle() async {
    if (_player.state.playing) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> skipToNext() async {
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
    await _player.dispose();
    await _volumeController.close();
    await _positionController.close();
    await _durationController.close();
    await _errorController.close();
    await _playInfoController.close();
  }

  @override
  Future<void> onTaskRemoved() {
    dispose();
    return super.onTaskRemoved();
  }
}
