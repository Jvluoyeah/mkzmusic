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
}
