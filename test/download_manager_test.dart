import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/download_manager_service.dart';
import 'package:mikazsukis_playlist/common/lyric_line.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/pages/user/download_manager_page.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late DownloadManagerService manager;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('lunote_dl_test_');
    manager = DownloadManagerService()..resetForTesting();
    manager.downloadDirResolverOverride = ([subFolder]) async {
      final dir = subFolder == null || subFolder.isEmpty
          ? Directory(p.join(tempDir.path, 'downloads'))
          : Directory(p.join(tempDir.path, 'downloads', subFolder));
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    };
    manager.indexFileResolverOverride = () async =>
        File(p.join(tempDir.path, 'downloads_index.json'));
  });

  tearDown(() async {
    manager.resetForTesting();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('downloads track with progress, sidecar lrc, persistence, and delete', () async {
    final seenProgress = <double>[];
    manager.playInfoFetcherOverride = (songId, {level}) async =>
        const SongPlayInfo(
          url: 'https://m801.music.126.net/test.flac',
          br: 999000,
          size: 1024,
          type: 'flac',
          level: 'lossless',
        );
    manager.lyricFetcherOverride = (songId) async => const [
      LyricLine(
        text: '春が灯り',
        translation: '当春光点亮',
        timestamp: Duration(seconds: 2),
      ),
    ];
    manager.fileTransferOverride =
        (url, savePath, {cancelToken, onProgress}) async {
          onProgress?.call(512, 1024);
          await File(savePath).writeAsBytes(List<int>.filled(1024, 7));
          onProgress?.call(1024, 1024);
        };
    void listener() {
      if (manager.activeTasks.isNotEmpty) {
        final pVal = manager.activeTasks.first.progress;
        if (pVal != null) seenProgress.add(pVal);
      }
    }

    manager.addListener(listener);
    const song = MediaItem(
      id: '1001',
      title: 'When Spring Glows',
      artist: 'Kenshi Yonezu',
      album: 'Spring',
    );
    final result = await manager.downloadSong(song);
    manager.removeListener(listener);

    expect(result.ok, isTrue);
    expect(result.savedPath, isNotNull);
    expect(await File(result.savedPath!).exists(), isTrue);
    final lrcPath = '${result.savedPath!.substring(0, result.savedPath!.lastIndexOf('.'))}.lrc';
    expect(await File(lrcPath).exists(), isTrue);
    expect(seenProgress, isNotEmpty);
    expect(manager.activeTasks, isEmpty);
    expect(manager.completedTasks.length, 1);
    expect(manager.completedTasks.first.formatBadge, 'FLAC');

    // Deleting with deleteFile=true removes both audio and sidecar .lrc.
    final deleted = await manager.deleteCompleted(
      manager.completedTasks.first,
      deleteFile: true,
    );
    expect(deleted, isTrue);
    expect(manager.completedTasks, isEmpty);
    expect(await File(result.savedPath!).exists(), isFalse);
    expect(await File(lrcPath).exists(), isFalse);
  });

  test('supports cancelling and retrying an active download', () async {
    final started = Completer<void>();
    var attempt = 0;
    manager.playInfoFetcherOverride = (songId, {level}) async =>
        const SongPlayInfo(
          url: 'https://m801.music.126.net/retry.mp3',
          br: 320000,
          size: 512,
          type: 'mp3',
          level: 'exhigh',
        );
    manager.lyricFetcherOverride = (songId) async => const [];
    manager.fileTransferOverride =
        (url, savePath, {cancelToken, onProgress}) async {
          attempt++;
          if (attempt == 1) {
            started.complete();
            await cancelToken!.whenCancel;
            throw DioException.requestCancelled(
              requestOptions: RequestOptions(path: url),
              reason: 'cancelled',
            );
          }
          await File(savePath).writeAsBytes(List<int>.filled(512, 3));
          onProgress?.call(512, 512);
        };

    const song = MediaItem(id: '2002', title: 'Fatal', artist: 'Artist');
    final future = manager.downloadSong(song);
    await started.future;
    expect(manager.runningCount, 1);
    final taskId = manager.activeTasks.first.id;
    manager.cancelTask(taskId);
    final cancelled = await future;
    expect(cancelled.cancelled, isTrue);
    expect(manager.activeTasks.first.status, DownloadTaskStatus.cancelled);

    final retried = await manager.retryTask(taskId);
    expect(retried?.ok, isTrue);
    expect(manager.activeTasks, isEmpty);
    expect(manager.completedTasks.length, 1);
  });

  test('discovers previously downloaded files from the download directory', () async {
    final dir = await manager.downloadDirResolverOverride!();
    final existing = File(p.join(dir.path, 'GHOST! - phonk.me.mp3'));
    await existing.writeAsBytes(List<int>.filled(2048, 1));

    await manager.refresh();
    expect(manager.completedTasks.length, 1);
    expect(manager.completedTasks.first.title, 'GHOST!');
    expect(manager.completedTasks.first.artist, 'phonk.me');
    expect(manager.completedTasks.first.formatBadge, 'MP3');
  });

  testWidgets('DownloadManagerPage displays completed and active tabs cleanly', (tester) async {
    await tester.runAsync(() async {
      final dir = await manager.downloadDirResolverOverride!();
      await File(p.join(dir.path, 'キミの記憶 - 川村ゆみ.flac'))
          .writeAsBytes(List<int>.filled(4096, 9));
      await manager.refresh();
    });

    await tester.pumpWidget(
      const MaterialApp(home: DownloadManagerPage()),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('下载管理'), findsOneWidget);
    expect(find.text('已下载单曲'), findsOneWidget);
    expect(find.text('正在下载'), findsOneWidget);
    expect(find.text('キミの記憶'), findsOneWidget);
    expect(find.text('FLAC'), findsOneWidget);

    await tester.tap(find.text('正在下载'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('暂无正在下载的任务'), findsOneWidget);
  });

  test('deduplicates concurrent clicks and distinguishes already-downloaded tracks', () async {
    final releaseTransfer = Completer<void>();
    var transferCalls = 0;
    manager.playInfoFetcherOverride = (songId, {level}) async =>
        const SongPlayInfo(
          url: 'https://m801.music.126.net/dedupe.flac',
          br: 999000,
          size: 512,
          type: 'flac',
          level: 'lossless',
        );
    manager.lyricFetcherOverride = (songId) async => const [];
    manager.fileTransferOverride =
        (url, savePath, {cancelToken, onProgress}) async {
          transferCalls++;
          if (transferCalls == 1) {
            await releaseTransfer.future;
          }
          await File(savePath).writeAsBytes(List<int>.filled(512, 5));
          onProgress?.call(512, 512);
        };

    const song = MediaItem(id: '3003', title: 'DedupeTrack', artist: 'Singer');
    final first = manager.downloadSong(song);
    // Let the first download register in-flight and start transferring.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final second = await manager.downloadSong(song);
    expect(second.alreadyRunning, isTrue);
    expect(second.alreadyDownloaded, isFalse);

    releaseTransfer.complete();
    final firstDone = await first;
    expect(firstDone.ok, isTrue);
    expect(firstDone.alreadyRunning, isFalse);
    expect(firstDone.alreadyDownloaded, isFalse);
    expect(transferCalls, 1);

    // Clicking download again after completion returns alreadyDownloaded without creating a duplicate file.
    final third = await manager.downloadSong(song);
    expect(third.ok, isTrue);
    expect(third.alreadyDownloaded, isTrue);
    expect(third.alreadyRunning, isFalse);
    expect(third.savedPath, firstDone.savedPath);
    expect(transferCalls, 1);

    // Explicit allowRedownload creates a fresh copy.
    final fourth = await manager.downloadSong(song, allowRedownload: true);
    expect(fourth.ok, isTrue);
    expect(fourth.alreadyDownloaded, isFalse);
    expect(fourth.savedPath, isNot(firstDone.savedPath));
    expect(transferCalls, 2);
  });

  test('restores completed download history across restart from JSON index', () async {
    manager.playInfoFetcherOverride = (songId, {level}) async =>
        const SongPlayInfo(
          url: 'https://m801.music.126.net/persist.flac',
          br: 999000,
          size: 256,
          type: 'flac',
          level: 'lossless',
        );
    manager.lyricFetcherOverride = (songId) async => const [];
    manager.fileTransferOverride =
        (url, savePath, {cancelToken, onProgress}) async {
          await File(savePath).writeAsBytes(List<int>.filled(256, 8));
        };

    const song = MediaItem(
      id: '4004',
      title: 'PersistedSong',
      artist: 'ArtistA',
      album: 'AlbumA',
    );
    final saved = await manager.downloadSong(song);
    expect(saved.ok, isTrue);

    // Simulate app restart: clear in-memory state and re-attach disk resolvers.
    manager.resetForTesting();
    manager.downloadDirResolverOverride = ([subFolder]) async {
      final dir = subFolder == null || subFolder.isEmpty
          ? Directory(p.join(tempDir.path, 'downloads'))
          : Directory(p.join(tempDir.path, 'downloads', subFolder));
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    };
    manager.indexFileResolverOverride = () async =>
        File(p.join(tempDir.path, 'downloads_index.json'));

    await manager.init();
    expect(manager.completedTasks.length, 1);
    expect(manager.completedTasks.first.songId, '4004');
    expect(manager.completedTasks.first.title, 'PersistedSong');
    expect(manager.completedTasks.first.savedPath, saved.savedPath);
    expect(manager.findCompletedMatch('4004'), isNotNull);
  });

  test('reports directory permission error clearly and recovers on retry', () async {
    var denyAccess = true;
    manager.downloadDirResolverOverride = ([subFolder]) async {
      if (denyAccess) {
        throw const FileSystemException('Permission denied');
      }
      final dir = Directory(p.join(tempDir.path, 'downloads'));
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    };
    manager.playInfoFetcherOverride = (songId, {level}) async =>
        const SongPlayInfo(
          url: 'https://m801.music.126.net/perm.mp3',
          br: 320000,
          size: 128,
          type: 'mp3',
          level: 'exhigh',
        );
    manager.lyricFetcherOverride = (songId) async => const [];
    manager.fileTransferOverride =
        (url, savePath, {cancelToken, onProgress}) async {
          await File(savePath).writeAsBytes(List<int>.filled(128, 2));
        };

    const song = MediaItem(id: '5005', title: 'PermSong', artist: 'ArtistB');
    final failed = await manager.downloadSong(song);
    expect(failed.ok, isFalse);
    expect(failed.errorMessage, '无法写入所选文件夹，请重新选择下载位置');
    expect(manager.runningCount, 0);
    expect(manager.activeTasks.single.status, DownloadTaskStatus.failed);

    denyAccess = false;
    final recovered = await manager.retryTask(manager.activeTasks.single.id);
    expect(recovered?.ok, isTrue);
    expect(manager.activeTasks, isEmpty);
    expect(manager.completedTasks.length, 1);
  });
}
