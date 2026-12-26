import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'lyric_line.dart';
import 'music_storage.dart';
import 'netease_api_service.dart';
import 'netease_network.dart';

enum DownloadTaskStatus {
  queued,
  downloading,
  completed,
  failed,
  cancelled,
}

class DownloadTask {
  final String id;
  final String songId;
  final String title;
  final String artist;
  final String album;
  final String artUri;
  final int durationMs;
  final String subFolder;
  final String requestedLevel;
  final String qualityLevel;
  final String format;
  final DownloadTaskStatus status;
  final int receivedBytes;
  final int totalBytes;
  final String? savedPath;
  final bool exportedToSafTree;
  final String? errorMessage;
  final DateTime createdAt;
  final DateTime? completedAt;

  const DownloadTask({
    required this.id,
    required this.songId,
    required this.title,
    required this.artist,
    this.album = '',
    this.artUri = '',
    this.durationMs = 0,
    this.subFolder = '',
    this.requestedLevel = '',
    this.qualityLevel = '',
    this.format = '',
    required this.status,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.savedPath,
    this.exportedToSafTree = false,
    this.errorMessage,
    required this.createdAt,
    this.completedAt,
  });

  double? get progress {
    if (status == DownloadTaskStatus.completed) return 1.0;
    if (totalBytes <= 0) return null;
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }

  bool get isRunning =>
      status == DownloadTaskStatus.queued ||
      status == DownloadTaskStatus.downloading;

  String get formatBadge {
    final ext = format.trim().toUpperCase();
    if (ext.isNotEmpty) return ext;
    return switch (qualityLevel.toLowerCase()) {
      'jymaster' => '母带',
      'sky' => '沉浸',
      'jyeffect' => '环绕',
      'hires' => 'Hi-Res',
      'lossless' => 'SQ',
      'exhigh' => 'HQ',
      _ => '',
    };
  }

  MediaItem toMediaItem() {
    final localPath = savedPath;
    final hasLocalFile =
        !exportedToSafTree &&
        localPath != null &&
        localPath.isNotEmpty &&
        File(localPath).existsSync();
    return MediaItem(
      id: hasLocalFile ? File(localPath).uri.toString() : songId,
      title: title,
      artist: artist.isEmpty ? '未知歌手' : artist,
      album: album,
      duration: durationMs > 0 ? Duration(milliseconds: durationMs) : null,
      artUri: artUri.isNotEmpty ? Uri.tryParse(artUri) : null,
    );
  }

  DownloadTask copyWith({
    String? qualityLevel,
    String? format,
    DownloadTaskStatus? status,
    int? receivedBytes,
    int? totalBytes,
    String? savedPath,
    bool? exportedToSafTree,
    String? errorMessage,
    bool clearError = false,
    DateTime? completedAt,
  }) {
    return DownloadTask(
      id: id,
      songId: songId,
      title: title,
      artist: artist,
      album: album,
      artUri: artUri,
      durationMs: durationMs,
      subFolder: subFolder,
      requestedLevel: requestedLevel,
      qualityLevel: qualityLevel ?? this.qualityLevel,
      format: format ?? this.format,
      status: status ?? this.status,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      savedPath: savedPath ?? this.savedPath,
      exportedToSafTree: exportedToSafTree ?? this.exportedToSafTree,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      createdAt: createdAt,
      completedAt: completedAt ?? this.completedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'songId': songId,
    'title': title,
    'artist': artist,
    'album': album,
    'artUri': artUri,
    'durationMs': durationMs,
    'subFolder': subFolder,
    'requestedLevel': requestedLevel,
    'qualityLevel': qualityLevel,
    'format': format,
    'totalBytes': totalBytes,
    'savedPath': savedPath,
    'exportedToSafTree': exportedToSafTree,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'completedAt': completedAt?.millisecondsSinceEpoch,
  };

  factory DownloadTask.fromJson(Map<String, dynamic> map) {
    final created = DateTime.fromMillisecondsSinceEpoch(
      (map['createdAt'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
    final completedMs = (map['completedAt'] as num?)?.toInt();
    final total = (map['totalBytes'] as num?)?.toInt() ?? 0;
    return DownloadTask(
      id: (map['id'] ?? '').toString(),
      songId: (map['songId'] ?? '').toString(),
      title: (map['title'] ?? '未知歌曲').toString(),
      artist: (map['artist'] ?? '').toString(),
      album: (map['album'] ?? '').toString(),
      artUri: (map['artUri'] ?? '').toString(),
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      subFolder: (map['subFolder'] ?? '').toString(),
      requestedLevel: (map['requestedLevel'] ?? '').toString(),
      qualityLevel: (map['qualityLevel'] ?? '').toString(),
      format: (map['format'] ?? '').toString(),
      status: DownloadTaskStatus.completed,
      receivedBytes: total,
      totalBytes: total,
      savedPath: map['savedPath']?.toString(),
      exportedToSafTree: map['exportedToSafTree'] == true,
      createdAt: created,
      completedAt: completedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(completedMs)
          : created,
    );
  }
}

class DownloadResult {
  final String? savedPath;
  final DownloadTask task;
  final String? errorMessage;
  final bool cancelled;
  final bool alreadyRunning;
  final bool alreadyDownloaded;

  const DownloadResult({
    required this.task,
    this.savedPath,
    this.errorMessage,
    this.cancelled = false,
    this.alreadyRunning = false,
    this.alreadyDownloaded = false,
  });

  bool get ok => savedPath != null && savedPath!.isNotEmpty && !cancelled;
}

typedef DownloadPlayInfoFetcher =
    Future<SongPlayInfo> Function(String songId, {String? level});
typedef DownloadLyricFetcher = Future<List<LyricLine>> Function(String songId);
typedef DownloadFileTransfer =
    Future<void> Function(
      String url,
      String savePath, {
      CancelToken? cancelToken,
      void Function(int received, int total)? onProgress,
    });
typedef DownloadDirectoryResolver = Future<Directory> Function([String? subFolder]);

/// Centralized song download queue and history manager reusing Lunote's
/// existing [NeteaseApiService] and [MusicStorage] interfaces.
class DownloadManagerService extends ChangeNotifier {
  DownloadManagerService._internal();
  static final DownloadManagerService _instance =
      DownloadManagerService._internal();
  factory DownloadManagerService() => _instance;

  static const _audioExts = {
    '.mp3',
    '.flac',
    '.m4a',
    '.aac',
    '.wav',
    '.ogg',
    '.opus',
    '.aiff',
    '.alac',
  };

  final List<DownloadTask> _active = [];
  final List<DownloadTask> _completed = [];
  final Map<String, CancelToken> _cancelTokens = {};
  final Map<String, Future<DownloadResult>> _inFlight = {};
  final Map<String, DateTime> _lastProgressNotify = {};
  bool _initialized = false;
  bool _scanning = false;

  @visibleForTesting
  DownloadPlayInfoFetcher? playInfoFetcherOverride;
  @visibleForTesting
  DownloadLyricFetcher? lyricFetcherOverride;
  @visibleForTesting
  DownloadFileTransfer? fileTransferOverride;
  @visibleForTesting
  DownloadDirectoryResolver? downloadDirResolverOverride;
  @visibleForTesting
  Future<File> Function()? indexFileResolverOverride;

  bool get isScanning => _scanning;
  List<DownloadTask> get activeTasks => List.unmodifiable(_active);
  List<DownloadTask> get completedTasks => List.unmodifiable(_completed);
  int get runningCount => _active.where((t) => t.isRunning).length;

  static String sanitizeFileName(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return cleaned.isEmpty || cleaned == '.' || cleaned == '..'
        ? 'track'
        : cleaned;
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '';
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }

  static Future<Directory> resolveDefaultDownloadDir([String? subFolder]) async {
    Directory baseDir;
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final dlDirs = await getExternalStorageDirectories(
          type: StorageDirectory.downloads,
        );
        baseDir = (dlDirs != null && dlDirs.isNotEmpty)
            ? dlDirs.first
            : (await getExternalStorageDirectory()) ??
                  await getApplicationDocumentsDirectory();
      } else {
        baseDir =
            (await getDownloadsDirectory()) ??
            await getApplicationDocumentsDirectory();
      }
    } catch (_) {
      baseDir = await getApplicationDocumentsDirectory();
    }
    final targetPath = subFolder == null || subFolder.isEmpty
        ? p.join(baseDir.path, 'MikazsukiPlaylist')
        : p.join(baseDir.path, 'MikazsukiPlaylist', sanitizeFileName(subFolder));
    final dir = Directory(targetPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory?> resolveActiveDownloadRoot({bool create = false}) async {
    if (downloadDirResolverOverride != null) {
      return downloadDirResolverOverride!();
    }
    final custom = await MusicStorage.folder();
    if (custom.isEmpty) {
      if (!create) {
        Directory baseDir;
        try {
          if (!kIsWeb && Platform.isAndroid) {
            final dlDirs = await getExternalStorageDirectories(
              type: StorageDirectory.downloads,
            );
            baseDir = (dlDirs != null && dlDirs.isNotEmpty)
                ? dlDirs.first
                : (await getExternalStorageDirectory()) ??
                      await getApplicationDocumentsDirectory();
          } else {
            baseDir =
                (await getDownloadsDirectory()) ??
                await getApplicationDocumentsDirectory();
          }
        } catch (_) {
          baseDir = await getApplicationDocumentsDirectory();
        }
        return Directory(p.join(baseDir.path, 'MikazsukiPlaylist'));
      }
      return resolveDefaultDownloadDir();
    }
    if (!kIsWeb && Platform.isAndroid) {
      // Android SAF tree URI is not a direct filesystem Directory.
      return null;
    }
    try {
      final resolved = await MusicStorage.display(custom);
      final dir = Directory(resolved);
      if (create && !await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<String> currentFolderDisplay() async {
    try {
      final custom = await MusicStorage.folder();
      if (custom.isNotEmpty) {
        return await MusicStorage.display(custom);
      }
      final root = await resolveActiveDownloadRoot();
      return root?.path ?? '默认下载目录';
    } catch (_) {
      return '默认下载目录';
    }
  }

  Future<void> openDownloadFolder([String? specificPath]) async {
    if (kIsWeb) return;
    try {
      String? target = specificPath;
      if (target == null || target.isEmpty) {
        final root = await resolveActiveDownloadRoot(create: true);
        target = root?.path;
      }
      if (target == null || target.isEmpty) return;
      if (Platform.isWindows) {
        final isFile = File(target).existsSync();
        await Process.run(
          'explorer.exe',
          isFile ? ['/select,', target] : [target],
        );
      } else if (Platform.isMacOS) {
        final isFile = File(target).existsSync();
        await Process.run('open', isFile ? ['-R', target] : [target]);
      } else if (Platform.isLinux) {
        final dir = File(target).existsSync() ? File(target).parent.path : target;
        await Process.run('xdg-open', [dir]);
      }
    } catch (_) {}
  }

  Future<File> _indexFile() async {
    if (indexFileResolverOverride != null) {
      return indexFileResolverOverride!();
    }
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'lunote_downloads.json'));
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await _loadIndex();
    await refresh();
  }

  Future<void> _loadIndex() async {
    try {
      final file = await _indexFile();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return;
      _completed
        ..clear()
        ..addAll(
          decoded
              .whereType<Map>()
              .map((m) => DownloadTask.fromJson(Map<String, dynamic>.from(m)))
              .where((t) => t.savedPath != null && t.savedPath!.isNotEmpty),
        );
      _sortCompleted();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveIndex() async {
    try {
      final file = await _indexFile();
      final payload = _completed.map((t) => t.toJson()).toList();
      await file.writeAsString(jsonEncode(payload));
    } catch (_) {}
  }

  void _sortCompleted() {
    _completed.sort((a, b) {
      final at = a.completedAt ?? a.createdAt;
      final bt = b.completedAt ?? b.createdAt;
      return bt.compareTo(at);
    });
  }

  /// Reconciles persisted download records against the configured download
  /// directory and discovers previously downloaded audio files automatically.
  Future<void> refresh() async {
    if (_scanning) return;
    _scanning = true;
    notifyListeners();
    try {
      if (!_initialized) {
        _initialized = true;
        await _loadIndex();
      }
      var changed = false;

      // Remove stale local records whose files were deleted outside the app.
      for (var i = _completed.length - 1; i >= 0; i--) {
        final item = _completed[i];
        if (item.exportedToSafTree) continue;
        final path = item.savedPath;
        if (path == null || path.isEmpty) {
          _completed.removeAt(i);
          changed = true;
          continue;
        }
        final file = File(path);
        if (!await file.exists()) {
          _completed.removeAt(i);
          changed = true;
        } else if (item.totalBytes <= 0) {
          try {
            final stat = await file.stat();
            _completed[i] = item.copyWith(
              receivedBytes: stat.size,
              totalBytes: stat.size,
            );
            changed = true;
          } catch (_) {}
        }
      }

      // Discover existing downloaded audio files in the configured folder.
      final root = await resolveActiveDownloadRoot();
      if (root != null && await root.exists()) {
        final indexedPaths = _completed
            .where((t) => !t.exportedToSafTree && t.savedPath != null)
            .map((t) => p.normalize(t.savedPath!).toLowerCase())
            .toSet();
        await for (final entity in root.list(
          recursive: true,
          followLinks: false,
        )) {
          if (entity is! File) continue;
          final ext = p.extension(entity.path).toLowerCase();
          if (!_audioExts.contains(ext)) continue;
          final key = p.normalize(entity.path).toLowerCase();
          if (indexedPaths.contains(key)) continue;
          try {
            final stat = await entity.stat();
            final stem = p.basenameWithoutExtension(entity.path);
            final parts = stem.split(' - ');
            final title = parts.first.trim().isEmpty ? stem : parts.first.trim();
            final artist = parts.length > 1
                ? parts.skip(1).join(' - ').trim()
                : '';
            final parentName = p.basename(entity.parent.path);
            final sub = p.equals(entity.parent.path, root.path)
                ? ''
                : parentName;
            _completed.add(
              DownloadTask(
                id: 'disk_${key.hashCode}',
                songId: entity.uri.toString(),
                title: title,
                artist: artist,
                album: sub,
                subFolder: sub,
                format: ext.replaceFirst('.', ''),
                status: DownloadTaskStatus.completed,
                receivedBytes: stat.size,
                totalBytes: stat.size,
                savedPath: entity.path,
                createdAt: stat.modified,
                completedAt: stat.modified,
              ),
            );
            indexedPaths.add(key);
            changed = true;
          } catch (_) {}
        }
      }

      if (changed) {
        _sortCompleted();
        await _saveIndex();
      }
    } finally {
      _scanning = false;
      notifyListeners();
    }
  }

  String _taskKey(MediaItem song, {String? subFolder, String? level}) =>
      '${song.id}|${subFolder ?? ''}|${level ?? ''}';

  bool isSongDownloading(String songId) =>
      _active.any((t) => t.songId == songId && t.isRunning);

  /// Returns an existing completed download matching [songId] (and optional
  /// [subFolder] / [level]) whose local audio file is still present on disk
  /// (or exported via Android SAF).
  DownloadTask? findCompletedMatch(
    String songId, {
    String? subFolder,
    String? level,
  }) {
    final normSub = subFolder?.trim() ?? '';
    final normLevel = level?.trim() ?? '';
    for (final task in _completed) {
      if (task.songId != songId) continue;
      if (task.subFolder != normSub) continue;
      if (normLevel.isNotEmpty &&
          task.requestedLevel.isNotEmpty &&
          task.requestedLevel != normLevel) {
        continue;
      }
      if (!task.exportedToSafTree) {
        final path = task.savedPath;
        if (path == null || path.isEmpty || !File(path).existsSync()) {
          continue;
        }
      }
      return task;
    }
    return null;
  }

  Future<DownloadResult> downloadSong(
    MediaItem song, {
    String? subFolder,
    String? level,
    bool allowRedownload = false,
  }) async {
    if (!_initialized) {
      _initialized = true;
      await _loadIndex();
    }
    final key = _taskKey(song, subFolder: subFolder, level: level);
    final running = _inFlight[key];
    if (running != null) {
      final existing = _active.firstWhere(
        (t) => t.id == key,
        orElse: () => _buildInitialTask(
          key,
          song,
          subFolder: subFolder,
          level: level,
        ),
      );
      return DownloadResult(task: existing, alreadyRunning: true);
    }
    if (!allowRedownload) {
      final completed = findCompletedMatch(
        song.id,
        subFolder: subFolder,
        level: level,
      );
      if (completed != null) {
        return DownloadResult(
          savedPath: completed.savedPath,
          task: completed,
          alreadyDownloaded: true,
        );
      }
    }

    final future = _runDownload(
      key,
      song,
      subFolder: subFolder,
      level: level,
    );
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    }
  }

  DownloadTask _buildInitialTask(
    String id,
    MediaItem song, {
    String? subFolder,
    String? level,
  }) {
    return DownloadTask(
      id: id,
      songId: song.id,
      title: song.title,
      artist: (song.artist ?? '').trim(),
      album: (song.album ?? '').trim(),
      artUri: song.artUri?.toString() ?? '',
      durationMs: song.duration?.inMilliseconds ?? 0,
      subFolder: subFolder?.trim() ?? '',
      requestedLevel: level?.trim() ?? '',
      status: DownloadTaskStatus.queued,
      createdAt: DateTime.now(),
    );
  }

  void _upsertActive(DownloadTask task) {
    final idx = _active.indexWhere((t) => t.id == task.id);
    if (idx >= 0) {
      _active[idx] = task;
    } else {
      _active.insert(0, task);
    }
    notifyListeners();
  }

  Future<DownloadResult> _runDownload(
    String key,
    MediaItem song, {
    String? subFolder,
    String? level,
  }) async {
    final cancelToken = CancelToken();
    _cancelTokens[key] = cancelToken;

    var task = _buildInitialTask(key, song, subFolder: subFolder, level: level);
    _upsertActive(task);

    try {
      final fetchInfo =
          playInfoFetcherOverride ??
          (String id, {String? level}) =>
              NeteaseApiService().songPlayInfo(id, level: level);
      final info = await fetchInfo(song.id, level: level);
      if (cancelToken.isCancelled) {
        task = task.copyWith(
          status: DownloadTaskStatus.cancelled,
          errorMessage: '已取消下载',
        );
        _upsertActive(task);
        return DownloadResult(task: task, cancelled: true);
      }
      if (info.url.isEmpty) {
        const msg = '无法获取音源（可能为会员专享或暂无版权）';
        task = task.copyWith(
          status: DownloadTaskStatus.failed,
          errorMessage: msg,
        );
        _upsertActive(task);
        return DownloadResult(task: task, errorMessage: msg);
      }

      final ext = RegExp(r'^[a-zA-Z0-9]{1,10}$').hasMatch(info.type.trim())
          ? info.type.trim().toLowerCase()
          : 'mp3';
      task = task.copyWith(
        status: DownloadTaskStatus.downloading,
        qualityLevel: info.level,
        format: ext,
        totalBytes: info.size > 0 ? info.size : task.totalBytes,
        clearError: true,
      );
      _upsertActive(task);

      final customFolder = downloadDirResolverOverride != null
          ? ''
          : await MusicStorage.folder();
      final exportToSaf = !kIsWeb && Platform.isAndroid && customFolder.isNotEmpty;
      final group = subFolder == null || subFolder.isEmpty
          ? ''
          : sanitizeFileName(subFolder);
      final dir = exportToSaf
          ? await (await getTemporaryDirectory()).createTemp('lunote-song-')
          : downloadDirResolverOverride != null
          ? await downloadDirResolverOverride!(group.isEmpty ? null : group)
          : customFolder.isEmpty
          ? await resolveDefaultDownloadDir(group)
          : Directory(
              group.isEmpty
                  ? await MusicStorage.display(customFolder)
                  : p.join(await MusicStorage.display(customFolder), group),
            );

      try {
        if (!await dir.exists()) await dir.create(recursive: true);

        final artist = (song.artist ?? '').trim();
        final original = sanitizeFileName(
          artist.isNotEmpty ? '${song.title} - $artist' : song.title,
        );
        final prefix = '${dir.path}${Platform.pathSeparator}';
        var baseName = original;
        var suffix = 1;
        while (await FileSystemEntity.type(
                  '$prefix$baseName.$ext',
                  followLinks: false,
                ) !=
                FileSystemEntityType.notFound ||
            await FileSystemEntity.type(
                  '$prefix$baseName.lrc',
                  followLinks: false,
                ) !=
                FileSystemEntityType.notFound) {
          baseName = '$original (${++suffix})';
        }
        final filePath = '$prefix$baseName.$ext';
        await File(filePath).create(exclusive: true);

        try {
          void handleProgress(int received, int total) {
            final effectiveTotal = total > 0 ? total : task.totalBytes;
            task = task.copyWith(
              receivedBytes: received,
              totalBytes: effectiveTotal,
            );
            final now = DateTime.now();
            final last = _lastProgressNotify[key];
            if (last == null ||
                now.difference(last).inMilliseconds >= 80 ||
                (effectiveTotal > 0 && received >= effectiveTotal)) {
              _lastProgressNotify[key] = now;
              _upsertActive(task);
            }
          }

          if (fileTransferOverride != null) {
            await fileTransferOverride!(
              info.url,
              filePath,
              cancelToken: cancelToken,
              onProgress: handleProgress,
            );
          } else {
            final dio = Dio(BaseOptions(headers: kNeteaseMediaHeaders));
            try {
              await dio.download(
                info.url,
                filePath,
                cancelToken: cancelToken,
                onReceiveProgress: handleProgress,
              );
            } finally {
              dio.close();
            }
          }
        } catch (_) {
          final partial = File(filePath);
          if (await partial.exists()) await partial.delete();
          rethrow;
        }

        // Save sidecar .lrc via existing NeteaseApiService.songLyric().
        final lrcPath = '$prefix$baseName.lrc';
        try {
          final fetchLyrics =
              lyricFetcherOverride ??
              (String id) => NeteaseApiService().songLyric(id);
          final lyrics = await fetchLyrics(song.id);
          if (lyrics.isNotEmpty) {
            final sb = StringBuffer();
            for (final line in lyrics) {
              final mins = line.timestamp.inMinutes.toString().padLeft(2, '0');
              final secs = (line.timestamp.inSeconds % 60).toString().padLeft(
                2,
                '0',
              );
              final ms = ((line.timestamp.inMilliseconds % 1000) ~/ 10)
                  .toString()
                  .padLeft(2, '0');
              sb.writeln('[$mins:$secs.$ms]${line.text}');
              if (line.translation != null && line.translation!.isNotEmpty) {
                sb.writeln('[$mins:$secs.$ms]${line.translation}');
              }
            }
            final lrcFile = File(lrcPath);
            await lrcFile.create(exclusive: true);
            await lrcFile.writeAsString(sb.toString());
          }
        } catch (_) {}

        int finalBytes = task.totalBytes;
        try {
          finalBytes = await File(filePath).length();
        } catch (_) {}

        String finalSavedPath = filePath;
        if (exportToSaf) {
          await MusicStorage.exportToTree(
            tree: customFolder,
            group: group,
            path: filePath,
          );
          if (await File(lrcPath).exists()) {
            try {
              await MusicStorage.exportToTree(
                tree: customFolder,
                group: group,
                path: lrcPath,
              );
            } on PlatformException {
              // Audio is already saved even if provider rejects sidecar lyrics.
            }
          }
          final displayRoot = await MusicStorage.display(customFolder);
          finalSavedPath =
              '$displayRoot/${group.isEmpty ? '' : '$group/'}${File(filePath).uri.pathSegments.last}';
        }

        final completed = task.copyWith(
          status: DownloadTaskStatus.completed,
          receivedBytes: finalBytes,
          totalBytes: finalBytes,
          savedPath: finalSavedPath,
          exportedToSafTree: exportToSaf,
          completedAt: DateTime.now(),
          clearError: true,
        );
        _active.removeWhere((t) => t.id == key);
        _completed.removeWhere((t) => t.savedPath == finalSavedPath);
        _completed.insert(0, completed);
        _sortCompleted();
        await _saveIndex();
        notifyListeners();
        return DownloadResult(savedPath: finalSavedPath, task: completed);
      } finally {
        if (exportToSaf && await dir.exists()) {
          await dir.delete(recursive: true);
        }
      }
    } on DioException catch (e) {
      if (CancelToken.isCancel(e) || cancelToken.isCancelled) {
        task = task.copyWith(
          status: DownloadTaskStatus.cancelled,
          errorMessage: '已取消下载',
        );
        _upsertActive(task);
        return DownloadResult(task: task, cancelled: true);
      }
      final msg = e.error is FileSystemException
          ? '无法写入所选文件夹，请重新选择下载位置'
          : '下载失败，请检查网络连接后重试';
      task = task.copyWith(
        status: DownloadTaskStatus.failed,
        errorMessage: msg,
      );
      _upsertActive(task);
      return DownloadResult(task: task, errorMessage: msg);
    } on FileSystemException {
      const msg = '无法写入所选文件夹，请重新选择下载位置';
      task = task.copyWith(
        status: DownloadTaskStatus.failed,
        errorMessage: msg,
      );
      _upsertActive(task);
      return DownloadResult(task: task, errorMessage: msg);
    } on PlatformException {
      const msg = '无法写入所选文件夹，请重新选择下载位置';
      task = task.copyWith(
        status: DownloadTaskStatus.failed,
        errorMessage: msg,
      );
      _upsertActive(task);
      return DownloadResult(task: task, errorMessage: msg);
    } catch (_) {
      if (cancelToken.isCancelled) {
        task = task.copyWith(
          status: DownloadTaskStatus.cancelled,
          errorMessage: '已取消下载',
        );
        _upsertActive(task);
        return DownloadResult(task: task, cancelled: true);
      }
      const msg = '下载失败，请检查网络连接和下载目录权限';
      task = task.copyWith(
        status: DownloadTaskStatus.failed,
        errorMessage: msg,
      );
      _upsertActive(task);
      return DownloadResult(task: task, errorMessage: msg);
    } finally {
      _cancelTokens.remove(key);
      _lastProgressNotify.remove(key);
    }
  }

  void cancelTask(String taskId) {
    final token = _cancelTokens[taskId];
    if (token != null && !token.isCancelled) {
      token.cancel('user_cancelled');
    }
  }

  Future<DownloadResult?> retryTask(String taskId) async {
    final idx = _active.indexWhere((t) => t.id == taskId);
    if (idx < 0) return null;
    final task = _active[idx];
    if (task.isRunning) return null;
    final song = MediaItem(
      id: task.songId,
      title: task.title,
      artist: task.artist,
      album: task.album,
      duration: task.durationMs > 0
          ? Duration(milliseconds: task.durationMs)
          : null,
      artUri: task.artUri.isNotEmpty ? Uri.tryParse(task.artUri) : null,
    );
    return downloadSong(
      song,
      subFolder: task.subFolder.isEmpty ? null : task.subFolder,
      level: task.requestedLevel.isEmpty ? null : task.requestedLevel,
    );
  }

  void removeActiveTask(String taskId) {
    cancelTask(taskId);
    _active.removeWhere((t) => t.id == taskId);
    notifyListeners();
  }

  void clearInactiveTasks() {
    _active.removeWhere((t) => !t.isRunning);
    notifyListeners();
  }

  Future<bool> deleteCompleted(
    DownloadTask task, {
    bool deleteFile = true,
  }) async {
    if (deleteFile && !task.exportedToSafTree && task.savedPath != null) {
      try {
        final audio = File(task.savedPath!);
        if (await audio.exists()) await audio.delete();
        final dot = task.savedPath!.lastIndexOf('.');
        if (dot > 0) {
          final lrc = File('${task.savedPath!.substring(0, dot)}.lrc');
          if (await lrc.exists()) await lrc.delete();
        }
      } catch (_) {}
    }
    final before = _completed.length;
    _completed.removeWhere(
      (t) => t.id == task.id && t.savedPath == task.savedPath,
    );
    if (_completed.length != before) {
      await _saveIndex();
      notifyListeners();
      return true;
    }
    return false;
  }

  @visibleForTesting
  void resetForTesting() {
    for (final token in _cancelTokens.values) {
      if (!token.isCancelled) token.cancel();
    }
    _cancelTokens.clear();
    _inFlight.clear();
    _lastProgressNotify.clear();
    _active.clear();
    _completed.clear();
    _initialized = false;
    _scanning = false;
    playInfoFetcherOverride = null;
    lyricFetcherOverride = null;
    fileTransferOverride = null;
    downloadDirResolverOverride = null;
    indexFileResolverOverride = null;
    notifyListeners();
  }
}
