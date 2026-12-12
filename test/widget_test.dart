import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/pages/catalog.dart';
import 'package:mikazsukis_playlist/pages/local_music.dart';
import 'package:mikazsukis_playlist/widgets/sleep_timer.dart';

void main() {
  testWidgets('collaborators are selected by ID without splitting band names', (
    tester,
  ) async {
    final song = NeteaseApiService.songFromJson({
      'id': 1,
      'name': 'Test',
      'artists': [
        {'id': 2, 'name': 'A/B'},
        {'id': 3, 'name': 'C'},
      ],
      'album': {'id': 4, 'name': 'Album'},
      'mvid': 5,
    });
    expect(songArtists(song).map((a) => a.id), [2, 3]);
    expect(song.extras?['albumId'], 4);
    expect(song.extras?['mv'], 5);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListTile(subtitle: SongCredits(song, showAlbum: true)),
        ),
      ),
    );
    expect(find.byTooltip('查看专辑'), findsOneWidget);
    await tester.tap(find.text('A/B / C'));
    await tester.pumpAndSettle();
    expect(find.text('A/B'), findsOneWidget);
    expect(find.text('C'), findsOneWidget);
  });
  test('compact song data preserves artist and album IDs', () {
    final song = NeteaseApiService.songFromJson({
      'id': 100,
      'ar': [
        {'id': 123, 'name': '歌手'},
      ],
      'al': {'id': 345},
      'mv': 456,
    });
    expect(songArtists(song).single.id, 123);
    expect(song.extras?['albumId'], 345);
    expect(song.extras?['mv'], 456);
  });
  testWidgets('sleep timer can be replaced and cancelled', (tester) async {
    int count = 0;
    final timer = SleepTimer(() => count++);
    addTearDown(timer.dispose);
    timer.schedule(const Duration(minutes: 1));
    timer.schedule(const Duration(minutes: 2));
    await tester.pump(const Duration(minutes: 1));
    expect(count, 0);
    await tester.pump(const Duration(minutes: 1));
    expect(count, 1);
    expect(timer.value, isNull);
    timer.schedule(const Duration(seconds: 1));
    timer.schedule(null);
    await tester.pump(const Duration(seconds: 2));
    expect(count, 1);
  });
  test('scan nested audio and open adjacent lyrics', () async {
    final temp = await Directory.systemTemp.createTemp('playlist_test');
    addTearDown(() => temp.delete(recursive: true));
    final dir = await Directory('${temp.path}/专辑').create();
    await File('${dir.path}/歌 #1 - 作者.FLAC').create();
    await File('${dir.path}/歌 #1 - 作者.lrc').writeAsString('[00:01.00]歌词');
    final song = (await scanMusic(temp)).single;
    expect(song.title, '歌 #1');
    expect(song.artist, '作者');
    expect((await NeteaseApiService().songLyric(song.id)), hasLength(1));
  });
}
