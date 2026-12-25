import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/pages/user/cloud_drive_page.dart';

void main() {
  test('CloudDriveResult parses matched and unmatched cloud tracks', () {
    final result = CloudDriveResult.fromJson({
      'code': 200,
      'count': 2,
      'size': '1610612736', // 1.50 GB
      'maxSize': '107374182400', // 100.00 GB
      'hasMore': false,
      'data': [
        {
          'songId': 1001,
          'songName': 'Raw Name',
          'artist': 'Raw Artist',
          'album': 'Raw Album',
          'fileName': 'Odd Dice.flac',
          'fileSize': 31457280,
          'bitrate': 999000,
          'simpleSong': {
            'id': 2002,
            'name': 'Odd Dice',
            'ar': [
              {'id': 11, 'name': 'millsage'},
            ],
            'al': {
              'id': 22,
              'name': 'Odd Dice EP',
              'picUrl': 'http://p1.music.126.net/test.jpg',
            },
            'dt': 215000,
            'mv': 0,
          },
        },
        {
          'songId': 3003,
          'songName': '',
          'artist': '未知',
          'album': '未知',
          'fileName': 'Demo Unmatched Track.mp3',
          'fileSize': 5242880,
          'bitrate': 320000,
          'simpleSong': {},
        },
      ],
    });

    expect(result.count, 2);
    expect(result.hasMore, isFalse);
    expect(CloudDriveResult.formatBytes(result.usedBytes), '1.50 GB');
    expect(CloudDriveResult.formatBytes(result.maxBytes), '100.00 GB');
    expect(result.tracks.length, 2);

    final matched = result.tracks[0];
    expect(matched.id, '2002');
    expect(matched.title, 'Odd Dice');
    expect(matched.artist, 'millsage');
    expect(matched.album, 'Odd Dice EP');
    expect(matched.artUri?.toString(), 'https://p1.music.126.net/test.jpg');
    expect(matched.extras?['cloud'], isTrue);
    expect(matched.extras?['matched'], isTrue);

    final unmatched = result.tracks[1];
    expect(unmatched.id, '3003');
    expect(unmatched.title, 'Demo Unmatched Track');
    expect(unmatched.artist, '云盘音乐');
    expect(unmatched.album, '');
    expect(unmatched.artUri, isNull);
    expect(unmatched.extras?['cloud'], isTrue);
    expect(unmatched.extras?['matched'], isFalse);
  });

  testWidgets('CloudDrivePage shows login prompt when signed out', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: CloudDrivePage(isLoggedInOverride: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('前往登录'), findsOneWidget);
  });

  testWidgets('CloudDrivePage loads, filters, and paginates on narrow screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(350, 640);
    addTearDown(tester.view.reset);

    var calls = 0;
    Future<CloudDriveResult> mockLoader({int limit = 50, int offset = 0}) async {
      calls++;
      if (offset == 0) {
        return CloudDriveResult.fromJson({
          'code': 200,
          'count': 2,
          'size': 536870912, // 512.0 MB
          'maxSize': 107374182400,
          'hasMore': true,
          'data': [
            {
              'songId': 101,
              'songName': 'Moonlight Drive',
              'artist': 'Miku',
              'fileName': 'Moonlight Drive.flac',
              'simpleSong': {},
            },
          ],
        });
      }
      return CloudDriveResult.fromJson({
        'code': 200,
        'count': 2,
        'size': 536870912,
        'maxSize': 107374182400,
        'hasMore': false,
        'data': [
          {
            'songId': 102,
            'songName': 'Starlight Demo',
            'artist': 'Mikazsuki',
            'fileName': 'Starlight Demo.mp3',
            'simpleSong': {},
          },
        ],
      });
    }

    await tester.pumpWidget(
      MaterialApp(
        home: CloudDrivePage(
          isLoggedInOverride: true,
          loader: mockLoader,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(find.text('共 2 首云盘歌曲'), findsOneWidget);
    expect(find.text('Moonlight Drive'), findsOneWidget);

    // Load second page
    await tester.tap(find.textContaining('加载更多'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Starlight Demo'), findsOneWidget);

    // Filter by keyword
    await tester.enterText(find.byType(TextField), 'Starlight');
    await tester.pumpAndSettle();
    expect(find.text('Starlight Demo'), findsOneWidget);
    expect(find.text('Moonlight Drive'), findsNothing);
  });

  test('parseAudioFilename extracts artist and title cleanly', () {
    expect(
      NeteaseApiService.parseAudioFilename(r'C:\Music\millsage - Odd Dice.flac'),
      ('Odd Dice', 'millsage'),
    );
    expect(
      NeteaseApiService.parseAudioFilename('/home/user/Music/millsage - Odd Dice.flac'),
      ('Odd Dice', 'millsage'),
    );
    expect(
      NeteaseApiService.parseAudioFilename('SoloTrack.mp3'),
      ('SoloTrack', '未知歌手'),
    );
  });

  testWidgets('CloudDrivePage supports download and delete management actions', (
    tester,
  ) async {
    final deletedIds = <String>[];
    final downloadedIds = <String>[];
    var tracks = [
      {
        'songId': 501,
        'songName': 'Cloud Track A',
        'artist': 'Artist A',
        'fileName': 'Cloud Track A.flac',
        'fileSize': 20971520,
        'bitrate': 999000,
        'simpleSong': {},
      },
      {
        'songId': 502,
        'songName': 'Cloud Track B',
        'artist': 'Artist B',
        'fileName': 'Cloud Track B.mp3',
        'fileSize': 5242880,
        'bitrate': 320000,
        'simpleSong': {},
      },
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: CloudDrivePage(
          isLoggedInOverride: true,
          loader: ({int limit = 50, int offset = 0}) async =>
              CloudDriveResult.fromJson({
                'code': 200,
                'count': tracks.length,
                'size': 26214400,
                'maxSize': 107374182400,
                'hasMore': false,
                'data': tracks,
              }),
          downloader: (song, {String? subFolder}) async {
            downloadedIds.add(song.id);
            return '/tmp/${song.title}.flac';
          },
          deleter: (ids) async {
            deletedIds.addAll(ids);
            tracks = tracks
                .where((t) => !ids.contains('${t['songId']}'))
                .toList();
            return (ok: true, message: '已从音乐云盘删除 ${ids.length} 首歌曲');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Single track download
    await tester.tap(find.byTooltip('下载到本地').first);
    await tester.pumpAndSettle();
    expect(downloadedIds, ['501']);

    // Single track delete with confirmation dialog
    await tester.tap(find.byTooltip('从云盘删除').first);
    await tester.pumpAndSettle();
    expect(find.text('从云盘删除歌曲'), findsOneWidget);
    await tester.tap(find.text('确认删除'));
    await tester.pumpAndSettle();
    expect(deletedIds, ['501']);
    expect(find.text('Cloud Track A'), findsNothing);
    expect(find.text('Cloud Track B'), findsOneWidget);
  });

  test('resolvePlaylistTracks loads all liked songs beyond 200 in original order', () async {
    final allIds = List<int>.generate(1250, (i) => 10000 + i);
    // Simulate first 20 returned inline by playlist/detail
    final inline = allIds
        .take(20)
        .map((id) => MediaItem(id: '$id', title: 'Song $id'))
        .toList();
    final batchSizes = <int>[];

    final resolved = await NeteaseApiService.resolvePlaylistTracks(
      trackIds: allIds,
      inlineTracks: inline,
      batchSize: 500,
      fetchBatch: (batch) async {
        batchSizes.add(batch.length);
        // Return in reversed order to verify ordering restoration
        return batch.reversed
            .map((id) => MediaItem(id: '$id', title: 'Song $id'))
            .toList();
      },
    );

    expect(resolved.length, 1250);
    expect(batchSizes, [500, 500, 230]);
    expect(resolved.first.id, '10000');
    expect(resolved[200].id, '10200');
    expect(resolved.last.id, '11249');
  });
}
