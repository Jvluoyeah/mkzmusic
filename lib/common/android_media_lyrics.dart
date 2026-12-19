import 'dart:async';
import 'dart:convert';
import 'package:audio_service/audio_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/lyric/mode/lyric_line.dart';
import 'mikazsuki_music_handler.dart';
import 'netease_api_service.dart';

const _preference = 'android.systemLyrics';
final systemLyricsEnabled = ValueNotifier(true);

Future<void> setSystemLyrics(bool enabled) async {
  systemLyricsEnabled.value = enabled;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_preference, enabled);
}

String _pad(int n) => n.toString().padLeft(2, '0');

/// OPlus timed lyrics travel in a single MediaMetadata string. The system
/// follows the existing session clock, including seeks and pauses.
String? encodeLyricInfo(MediaItem song, List<LyricLine> lines) {
  final original = StringBuffer(), translated = StringBuffer();
  // Leave space for artwork and other fields in Android binder transactions.
  const maxUnits = 96000;
  for (final line in lines) {
    final time = line.timestamp;
    final text = line.text.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    if (time.isNegative || text.isEmpty) continue;
    final ms = (time.inMilliseconds % 1000).toString().padLeft(3, '0');
    final tag = '[${_pad(time.inMinutes)}:${_pad(time.inSeconds % 60)}.$ms]';
    original.writeln('$tag$text');
    final translation =
        line.translation?.replaceAll(RegExp(r'[\r\n]+'), ' ').trim() ?? '';
    if (translation.isNotEmpty) translated.writeln('$tag$translation');
    if (original.length > maxUnits) return null;
  }
  if (original.isEmpty) return null;
  final data = <String, String>{
    'songId': song.id.startsWith('file:')
        ? sha256.convert(utf8.encode(song.id)).toString()
        : song.id,
    'songName': song.title,
    'artist': song.artist ?? '',
    if (song.album?.isNotEmpty ?? false) 'album': song.album!,
    'lyric': original.toString().trimRight(),
    if (translated.isNotEmpty && translated.length + original.length < maxUnits)
      'translation': translated.toString().trimRight(),
  };
  var result = jsonEncode(data);
  if (result.length > maxUnits && data.remove('translation') != null)
    result = jsonEncode(data);
  return result.length <= maxUnits ? result : null;
}

/// audio_service maps string extras directly into MediaMetadataCompat.
/// Do not change artist/title to simulate lyric lines or update the session
/// on every position tick. Keep app metadata and the queue untouched.
class AndroidMediaLyrics extends CompositeAudioHandler {
  final _output = BehaviorSubject<MediaItem?>.seeded(null);
  @override
  ValueStream<MediaItem?> get mediaItem => _output;
  final Future<List<LyricLine>> Function(String) _fetch;
  MediaItem? _song;
  String? _info;
  int _generation = 0;
  Timer? _retry;

  AndroidMediaLyrics(
    MikazsukiMusicHandler player,
    SharedPreferences prefs, {
    Future<List<LyricLine>> Function(String)? fetch,
  }) : _fetch = fetch ?? NeteaseApiService().songLyric,
       super(player) {
    systemLyricsEnabled.value = prefs.getBool(_preference) ?? true;
    systemLyricsEnabled.addListener(_configure);
    player.mediaItem.listen((item) {
      final changed = item?.id != _song?.id;
      _song = item;
      if (changed) {
        _configure();
      } else {
        _publish();
      }
    });
  }

  void _configure() {
    _retry?.cancel();
    final generation = ++_generation;
    final item = _song;
    _info = null;
    _publish();
    if (item == null || !systemLyricsEnabled.value) return;
    unawaited(_load(item, generation));
  }

  Future<void> _load(MediaItem item, int generation, [int attempt = 0]) async {
    try {
      final lines = await _fetch(item.id);
      if (generation != _generation) return;
      _info = encodeLyricInfo(item, lines);
      if (_info != null) {
        _publish();
        return;
      }
      if (lines.isNotEmpty) return;
    } catch (_) {
      // Original media metadata remains usable offline.
    }
    if (generation != _generation ||
        item.id.startsWith('file:') ||
        attempt >= 2) {
      return;
    }
    _retry = Timer(Duration(seconds: attempt == 0 ? 2 : 6), () {
      if (generation == _generation) {
        unawaited(_load(item, generation, attempt + 1));
      }
    });
  }

  void _publish() {
    final song = _song;
    if (song == null) {
      _output.add(null);
      return;
    }
    // Only use the player's header-aware local artwork cache for remote covers.
    final remote = const {'https', 'http'}.contains(song.artUri?.scheme);
    final extras = <String, dynamic>{...?song.extras}..remove('lyricInfo');
    if (_info != null) extras['lyricInfo'] = _info;
    _output.add(
      song.copyWith(artUri: remote ? null : song.artUri, extras: extras),
    );
  }
}
