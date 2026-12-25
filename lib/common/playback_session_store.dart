import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Serializable snapshot of the user's last active playback session.
class PlaybackSessionSnapshot {
  static const int schemaVersion = 1;
  static const int maxPersistedTracks = 500;

  final List<MediaItem> queue;
  final int index;
  final String queueName;
  final Duration position;

  const PlaybackSessionSnapshot({
    required this.queue,
    required this.index,
    this.queueName = '',
    this.position = Duration.zero,
  });

  /// Trims oversized queues around [index] while preserving the active track.
  PlaybackSessionSnapshot bounded({int maxTracks = maxPersistedTracks}) {
    if (queue.isEmpty) return this;
    final safeIndex = index.clamp(0, queue.length - 1);
    if (queue.length <= maxTracks) {
      return PlaybackSessionSnapshot(
        queue: queue,
        index: safeIndex,
        queueName: queueName,
        position: position < Duration.zero ? Duration.zero : position,
      );
    }
    final half = maxTracks ~/ 2;
    var start = safeIndex - half;
    if (start < 0) start = 0;
    var end = start + maxTracks;
    if (end > queue.length) {
      end = queue.length;
      start = (end - maxTracks).clamp(0, queue.length);
    }
    return PlaybackSessionSnapshot(
      queue: queue.sublist(start, end),
      index: safeIndex - start,
      queueName: queueName,
      position: position < Duration.zero ? Duration.zero : position,
    );
  }

  Map<String, dynamic> toJson() {
    final normalized = bounded();
    return {
      'version': schemaVersion,
      'queueName': normalized.queueName,
      'index': normalized.index,
      'positionMs': normalized.position.inMilliseconds,
      'queue': normalized.queue.map(_mediaItemToJson).toList(growable: false),
    };
  }

  static PlaybackSessionSnapshot? fromJson(
    Map<String, dynamic> json, {
    bool Function(String uri)? localFileExists,
  }) {
    final rawQueue = json['queue'];
    if (rawQueue is! List || rawQueue.isEmpty) return null;

    final rawIndex = (json['index'] as num?)?.toInt() ?? 0;
    final queueName = (json['queueName'] ?? '').toString();
    final rawPosMs = (json['positionMs'] as num?)?.toInt() ?? 0;
    final checkLocal = localFileExists ?? _defaultLocalFileExists;

    final items = <MediaItem>[];
    var mappedIndex = -1;
    var activeKept = false;

    for (var i = 0; i < rawQueue.length; i++) {
      final entry = rawQueue[i];
      if (entry is! Map) continue;
      final item = _mediaItemFromJson(Map<String, dynamic>.from(entry));
      if (item == null) continue;
      if (item.id.startsWith('file:') && !checkLocal(item.id)) {
        continue;
      }
      if (i == rawIndex) {
        mappedIndex = items.length;
        activeKept = true;
      } else if (mappedIndex == -1 && i > rawIndex) {
        mappedIndex = items.length;
      }
      items.add(item);
    }

    if (items.isEmpty) return null;
    final safeIndex = (mappedIndex == -1 ? items.length - 1 : mappedIndex)
        .clamp(0, items.length - 1);

    final trackDuration = items[safeIndex].duration;
    var pos = (activeKept && rawPosMs > 0)
        ? Duration(milliseconds: rawPosMs)
        : Duration.zero;
    if (trackDuration != null &&
        trackDuration > Duration.zero &&
        pos > trackDuration) {
      pos = Duration.zero;
    }

    return PlaybackSessionSnapshot(
      queue: items,
      index: safeIndex,
      queueName: queueName,
      position: pos,
    );
  }

  static bool _defaultLocalFileExists(String uri) {
    try {
      return File.fromUri(Uri.parse(uri)).existsSync();
    } catch (_) {
      return false;
    }
  }

  static Map<String, dynamic> _mediaItemToJson(MediaItem item) {
    final map = <String, dynamic>{
      'id': item.id,
      'title': item.title,
      if (item.artist != null) 'artist': item.artist,
      if (item.album != null) 'album': item.album,
      if (item.artUri != null) 'artUri': item.artUri.toString(),
      if (item.duration != null) 'durationMs': item.duration!.inMilliseconds,
    };
    final extras = _sanitizeMap(item.extras);
    if (extras != null && extras.isNotEmpty) {
      map['extras'] = extras;
    }
    return map;
  }

  static MediaItem? _mediaItemFromJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString();
    if (id.isEmpty) return null;
    final title = (json['title'] ?? '').toString();
    final artist = json['artist']?.toString();
    final album = json['album']?.toString();
    final artUriRaw = json['artUri']?.toString();
    Uri? artUri;
    if (artUriRaw != null && artUriRaw.isNotEmpty) {
      artUri = Uri.tryParse(artUriRaw);
    }
    final durationMs = (json['durationMs'] as num?)?.toInt();
    final rawExtras = json['extras'];
    final extras = rawExtras is Map
        ? Map<String, dynamic>.from(rawExtras)
        : null;

    return MediaItem(
      id: id,
      title: title,
      artist: artist,
      album: album,
      artUri: artUri,
      duration: durationMs != null && durationMs > 0
          ? Duration(milliseconds: durationMs)
          : null,
      extras: extras,
    );
  }

  static Map<String, dynamic>? _sanitizeMap(Map<String, dynamic>? input) {
    if (input == null || input.isEmpty) return null;
    final out = <String, dynamic>{};
    input.forEach((key, value) {
      final clean = _sanitizeValue(value);
      if (clean != null) {
        out[key] = clean;
      }
    });
    return out;
  }

  static Object? _sanitizeValue(Object? value) {
    if (value == null || value is num || value is bool || value is String) {
      return value;
    }
    if (value is List) {
      return value.map(_sanitizeValue).where((e) => e != null).toList();
    }
    if (value is Map) {
      final out = <String, dynamic>{};
      value.forEach((k, v) {
        final clean = _sanitizeValue(v);
        if (clean != null) {
          out[k.toString()] = clean;
        }
      });
      return out;
    }
    return null;
  }
}

/// Persists and restores [PlaybackSessionSnapshot] as an atomic JSON file.
class PlaybackSessionStore {
  final Future<File> Function()? _fileResolver;

  PlaybackSessionStore({Future<File> Function()? fileResolver})
    : _fileResolver = fileResolver;

  Future<File> _resolveFile() async {
    if (_fileResolver != null) return _fileResolver();
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}${Platform.pathSeparator}playback_session.json');
  }

  // A clear must wait for earlier writes, and a slow save must never win
  // over a newer snapshot. Both operations handle their own I/O failures.
  Future<void> _pending = Future.value();

  Future<void> save(PlaybackSessionSnapshot snapshot) =>
      _pending = _pending.then((_) => _save(snapshot));

  Future<void> _save(PlaybackSessionSnapshot snapshot) async {
    if (kIsWeb || snapshot.queue.isEmpty) return;
    try {
      final file = await _resolveFile();
      final tmp = File('${file.path}.tmp');
      final encoded = jsonEncode(snapshot.toJson());
      await tmp.writeAsString(encoded);
      await tmp.rename(file.path);
    } catch (e) {
      debugPrint('PlaybackSessionStore save error: $e');
    }
  }

  Future<PlaybackSessionSnapshot?> load({
    bool Function(String uri)? localFileExists,
  }) async {
    if (kIsWeb) return null;
    await _pending;
    try {
      final file = await _resolveFile();
      if (!await file.exists()) return null;
      final content = await file.readAsString();
      if (content.trim().isEmpty) return null;
      final decoded = jsonDecode(content);
      if (decoded is! Map) return null;
      return PlaybackSessionSnapshot.fromJson(
        Map<String, dynamic>.from(decoded),
        localFileExists: localFileExists,
      );
    } catch (e) {
      debugPrint('PlaybackSessionStore load error: $e');
      return null;
    }
  }

  Future<void> clear() => _pending = _pending.then((_) => _clear());

  Future<void> _clear() async {
    if (kIsWeb) return;
    try {
      final file = await _resolveFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      debugPrint('PlaybackSessionStore clear error: $e');
    }
  }
}
