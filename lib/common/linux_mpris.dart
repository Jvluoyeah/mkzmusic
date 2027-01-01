import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_service_mpris/metadata.dart';
import 'package:audio_service_mpris/mpris.dart';
import 'package:dbus/dbus.dart';

import 'app_name.dart';
import 'mikazsuki_music_handler.dart';

/// Reuse the plugin's D-Bus interface, but bind commands to the live handler.
/// Its default adapter acknowledges Seek without dispatching it and always
/// reports full volume.
class LinuxMpris extends OrgMprisMediaPlayer2 {
  LinuxMpris(this._player)
    : super(
        path: DBusObjectPath('/org/mpris/MediaPlayer2'),
        identity: appDisplayName,
      );

  final MikazsukiMusicHandler _player;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  final busName = 'org.mpris.MediaPlayer2.com.mikazsuki.playlist.instance$pid';
  int _track = 0;
  String? _mediaId;

  Future<void> start() async {
    final bus = DBusClient.session();
    try {
      await bus.registerObject(this);
      _subscriptions.add(_player.mediaItem.listen(_updateTrack));
      _subscriptions.add(
        _player.playbackState.listen((state) {
          playbackState = state.playing
              ? 'Playing'
              : state.processingState == AudioProcessingState.idle
              ? 'Stopped'
              : 'Paused';
        }),
      );
      _subscriptions.add(
        _player.volumeStream.distinct().listen((volume) {
          unawaited(
            emitPropertiesChanged(
              'org.mpris.MediaPlayer2.Player',
              changedProperties: {'Volume': DBusDouble(volume / 100)},
            ),
          );
        }, onDone: dispose),
      );
      final reply = await bus.requestName(
        busName,
        flags: {DBusRequestNameFlag.doNotQueue},
      );
      if (reply != DBusRequestNameReply.primaryOwner) {
        throw StateError('MPRIS name unavailable');
      }
    } catch (_) {
      await dispose();
      rethrow;
    }
  }

  Future<void> dispose() async {
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    final bus = client;
    if (bus == null) return;
    try {
      await bus.unregisterObject(this);
    } finally {
      client = null;
      await bus.close();
    }
  }

  // Use an opaque path so local file names never become D-Bus identifiers.
  DBusObjectPath get _trackPath =>
      DBusObjectPath('/org/mpris/MediaPlayer2/track/$_track');

  void _updateTrack(MediaItem? item) {
    if (_mediaId != item?.id) {
      _mediaId = item?.id;
      _track++;
    }
    metadata = _TrackMetadata(item, _trackPath);
  }

  @override
  DBusDouble getVolume() => DBusDouble(_player.currentVolume / 100);

  @override
  Future<DBusMethodResponse> setVolume(double value) {
    if (!value.isFinite) {
      return Future.value(DBusMethodErrorResponse.invalidArgs());
    }
    return _run(() => _player.setVolume(value.clamp(0.0, 1.0) * 100));
  }

  @override
  DBusInt64 getPosition() => DBusInt64(_player.currentPosition.inMicroseconds);

  @override
  Future<DBusMethodResponse> doSeek(int offset) => _run(() async {
    if (_player.mediaItem.value == null) return;
    final current = _player.currentPosition.inMicroseconds;
    final end = _duration.inMicroseconds;
    if (end > 0 && offset > end - current) {
      await _player.skipToNext();
      return;
    }
    if (offset > 0 && current + offset < 0) {
      throw RangeError.value(offset);
    }
    await _seek(
      Duration(microseconds: offset < -current ? 0 : current + offset),
    );
  });

  Duration get _duration => _player.currentDuration > Duration.zero
      ? _player.currentDuration
      : _player.mediaItem.value?.duration ?? Duration.zero;

  @override
  Future<DBusMethodResponse> doSetPosition(String trackId, int position) =>
      _run(() async {
        // audio_service_mpris 0.2.1 passes DBusObjectPath.toString().
        if (trackId != _trackPath.toString() && trackId != _trackPath.value) {
          return;
        }
        if (_mediaId == null ||
            _mediaId != _player.mediaItem.value?.id ||
            position < 0) {
          return;
        }
        final target = Duration(microseconds: position);
        if (_duration > Duration.zero && target > _duration) return;
        await _seek(target);
      });

  Future<void> _seek(Duration target) async {
    final track = _track;
    await _player.seek(target);
    if (track == _track) await emitSeeked(_player.currentPosition);
  }

  @override
  Future<DBusMethodResponse> doOpenUri(String uri) async =>
      DBusMethodErrorResponse.notSupported();

  @override
  Future<DBusMethodResponse> doPlay() => _run(_player.play);
  @override
  Future<DBusMethodResponse> doPause() => _run(_player.pause);
  @override
  Future<DBusMethodResponse> doPlayPause() => _run(_player.toggle);
  @override
  Future<DBusMethodResponse> doStop() => _run(_player.stop);
  @override
  Future<DBusMethodResponse> doNext() => _run(_player.skipToNext);
  @override
  Future<DBusMethodResponse> doPrevious() => _run(_player.skipToPrevious);

  Future<DBusMethodResponse> _run(Future<void> Function() command) async {
    try {
      await command();
      return DBusMethodSuccessResponse([]);
    } catch (_) {
      return DBusMethodErrorResponse.failed();
    }
  }
}

class _TrackMetadata extends Metadata {
  _TrackMetadata(MediaItem? item, this.path)
    : super(
        title: item?.title ?? '',
        length: item?.duration,
        artist: item?.artist == null ? null : [item!.artist!],
        artUrl: item?.artUri?.toString(),
        album: item?.album,
        genre: item?.genre == null ? null : [item!.genre!],
      );

  final DBusObjectPath path;

  @override
  DBusValue toValue() => DBusDict.stringVariant({
    ...super.toValue().asStringVariantDict(),
    'mpris:trackid': path,
  });
}
