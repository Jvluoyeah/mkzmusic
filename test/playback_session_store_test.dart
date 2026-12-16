import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/playback_session_store.dart';

void main() {
  test('round-trips queue, index, queueName, position, and clean extras', () {
    final snapshot = PlaybackSessionSnapshot(
      queue: [
        MediaItem(
          id: '1001',
          title: 'Odd Dice',
          artist: 'millsage',
          album: 'Odd Dice',
          artUri: Uri.parse('https://p1.music.126.net/cover.jpg'),
          duration: const Duration(minutes: 4, seconds: 12),
          extras: {
            'sourceId': 'playlist-1',
            'credits': '[{"id":1,"name":"millsage"}]',
            'unserializable': Object(),
          },
        ),
        const MediaItem(
          id: '1002',
          title: 'Second Track',
          artist: 'Artist B',
          duration: Duration(minutes: 3),
        ),
      ],
      index: 1,
      queueName: 'favorites',
      position: const Duration(seconds: 47),
    );

    final restored = PlaybackSessionSnapshot.fromJson(snapshot.toJson());
    expect(restored, isNotNull);
    expect(restored!.queue.length, 2);
    expect(restored.index, 1);
    expect(restored.queueName, 'favorites');
    expect(restored.position, const Duration(seconds: 47));
    expect(restored.queue.first.id, '1001');
    expect(restored.queue.first.artUri.toString(),
        'https://p1.music.126.net/cover.jpg');
    expect(restored.queue.first.extras?['sourceId'], 'playlist-1');
    expect(restored.queue.first.extras?.containsKey('unserializable'), isFalse);
  });

  test('bounds oversized queues around the active track', () {
    final tracks = List.generate(
      620,
      (i) => MediaItem(id: 'song-$i', title: 'Track $i'),
    );
    final snapshot = PlaybackSessionSnapshot(
      queue: tracks,
      index: 410,
      queueName: 'big-list',
      position: const Duration(seconds: 12),
    );

    final bounded = snapshot.bounded(maxTracks: 100);
    expect(bounded.queue.length, 100);
    expect(bounded.queue[bounded.index].id, 'song-410');
  });

  test('filters missing local files and adjusts index', () {
    final snapshot = PlaybackSessionSnapshot(
      queue: const [
        MediaItem(id: 'file:///music/missing.flac', title: 'Missing'),
        MediaItem(id: 'file:///music/existing.flac', title: 'Existing'),
        MediaItem(id: '2001', title: 'Online Song'),
      ],
      index: 1,
      queueName: 'mixed',
      position: const Duration(seconds: 30),
    );

    final restored = PlaybackSessionSnapshot.fromJson(
      snapshot.toJson(),
      localFileExists: (uri) => uri.endsWith('existing.flac'),
    );
    expect(restored, isNotNull);
    expect(restored!.queue.map((e) => e.id).toList(), [
      'file:///music/existing.flac',
      '2001',
    ]);
    expect(restored.index, 0);

    final allMissing = PlaybackSessionSnapshot.fromJson(
      const PlaybackSessionSnapshot(
        queue: [MediaItem(id: 'file:///music/gone.mp3', title: 'Gone')],
        index: 0,
      ).toJson(),
      localFileExists: (_) => false,
    );
    expect(allMissing, isNull);
  });

  test('resets out-of-range position to zero', () {
    final restored = PlaybackSessionSnapshot.fromJson(
      const PlaybackSessionSnapshot(
        queue: [
          MediaItem(
            id: '3001',
            title: 'Short',
            duration: Duration(seconds: 60),
          ),
        ],
        index: 0,
        position: Duration(seconds: 120),
      ).toJson(),
    );
    expect(restored, isNotNull);
    expect(restored!.position, Duration.zero);
  });

  test('PlaybackSessionStore saves, loads, and clears atomically', () async {
    final dir = await Directory.systemTemp.createTemp('session_store_test');
    addTearDown(() async {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    });
    final store = PlaybackSessionStore(
      fileResolver: () async => File('${dir.path}/playback_session.json'),
    );

    expect(await store.load(), isNull);

    await store.save(
      const PlaybackSessionSnapshot(
        queue: [MediaItem(id: '4001', title: 'Saved Track')],
        index: 0,
        queueName: 'daily',
        position: Duration(seconds: 15),
      ),
    );

    final loaded = await store.load();
    expect(loaded, isNotNull);
    expect(loaded!.queue.single.id, '4001');
    expect(loaded.position, const Duration(seconds: 15));

    await store.clear();
    expect(await store.load(), isNull);
  });
}
