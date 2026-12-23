import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/android_media_lyrics.dart';
import 'package:mikazsukis_playlist/common/playback_health.dart';
import 'package:mikazsukis_playlist/widgets/lyric/mode/lyric_line.dart';

class _Player extends BaseAudioHandler implements MikazsukiMusicHandler {
  @override
  Future<void> updateQueue(
    List<MediaItem> songs, {
    int index = 0,
    String queueName = '',
    bool save = true,
    bool autoPlay = true,
    bool fromRoom = false,
    Duration? position,
  }) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'system receives one timeline per song and rejects stale lyrics',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final old = Completer<List<LyricLine>>();
      final player = _Player();
      final adapter = AndroidMediaLyrics(
        player,
        await SharedPreferences.getInstance(),
        fetch: (id) async => id == 'old'
            ? old.future
            : [
                LyricLine(text: 'One', timestamp: Duration.zero),
                LyricLine(text: 'Two', timestamp: const Duration(seconds: 5)),
              ],
      );
      player.mediaItem.add(const MediaItem(id: 'old', title: 'Old'));
      player.playbackState.add(
        PlaybackState(
          playing: true,
          processingState: AudioProcessingState.ready,
        ),
      );
      await tester.pump();
      player.mediaItem.add(
        const MediaItem(id: 'new', title: 'New', artist: 'Artist'),
      );
      await tester.pump();
      old.complete([LyricLine(text: 'Stale', timestamp: Duration.zero)]);
      await tester.pump();
      final item = adapter.mediaItem.value!;
      final info = jsonDecode(item.extras!['lyricInfo'] as String);
      expect(info['lyric'], '[00:00.000]One\n[00:05.000]Two');
      expect(info['songId'], 'new');
      expect(item.artist, 'Artist');
      expect(item.title, 'New');
      expect(player.mediaItem.value?.extras, isNull);
      player.playbackState.add(
        PlaybackState(
          playing: false,
          processingState: AudioProcessingState.ready,
        ),
      );
      await tester.pump();
      expect(adapter.mediaItem.value, same(item));
      player.mediaItem.add(
        item.copyWith(artUri: Uri.file('/cover.jpg'), extras: {'key': 'value'}),
      );
      await tester.pump();
      expect(
        adapter.mediaItem.value!.extras?['lyricInfo'],
        item.extras?['lyricInfo'],
      );
      expect(adapter.mediaItem.value!.artUri, Uri.file('/cover.jpg'));
      await setSystemLyrics(false);
      await tester.pump();
      expect(adapter.mediaItem.value!.extras, {'key': 'value'});
      expect(adapter.mediaItem.value!.artist, 'Artist');
    },
  );
  testWidgets('retry empty and failed lyrics only while current', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final p = _Player();
    int calls = 0;
    final a = AndroidMediaLyrics(
      p,
      await SharedPreferences.getInstance(),
      fetch: (id) async {
        if (++calls == 1) throw TimeoutException('offline');
        if (calls == 2 || id == 'cancel') return [];
        return [LyricLine(text: 'line', timestamp: Duration.zero)];
      },
    );
    p.mediaItem.add(const MediaItem(id: '1', title: 'test'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 6));
    expect(a.mediaItem.value!.extras?['lyricInfo'], isNotNull);
    p.mediaItem.add(const MediaItem(id: 'cancel', title: 'test'));
    await tester.pump();
    await setSystemLyrics(false);
    await tester.pump(const Duration(seconds: 10));
    expect(calls, 4);
  });
  Duration sec(int n) => Duration(seconds: n);
  test('mobile allows a growing buffer to finish but caps the wait', () {
    final health = PlaybackHealth();
    bool sample(int time, int buffered) => health.stalled(
      sec(time),
      sec(20),
      sec(buffered),
      mobileBuffering: true,
    );
    expect(sample(0, 20), isFalse);
    expect(sample(8, 23), isFalse);
    expect(sample(14, 24), isFalse);
    expect(sample(18, 25), isTrue);
    health.reset();
    expect(sample(20, 20), isFalse);
    expect(sample(28, 20), isTrue);
  });
  test('only distinct repeated mobile underruns request lower quality', () {
    final health = PlaybackHealth();
    bool sample(int time, int pos) => health.stalled(
      sec(time),
      sec(pos),
      sec(pos),
      mobileBuffering: true,
      canReduceQuality: true,
    );
    for (var i = 0; i < 3; i++) {
      expect(sample(i * 10, 10 + i), isFalse);
      expect(sample(i * 10 + 2, 10 + i), isFalse);
      expect(sample(i * 10 + 4, 10 + i), i == 2);
    }
    expect(health.frequentUnderruns, isTrue);
    health.reset();
    expect(health.frequentUnderruns, isFalse);
  });
  test('stalls depend on available audio and reset on interruption', () {
    final health = PlaybackHealth();
    expect(health.stalled(sec(0), sec(12), sec(20)), isFalse);
    expect(health.stalled(sec(8), sec(12), sec(20)), isTrue);
    health.reset();
    expect(health.stalled(sec(24), sec(12), sec(12)), isFalse);
    expect(health.stalled(sec(36), sec(12), sec(12)), isFalse);
    expect(health.stalled(sec(38), sec(12), sec(12)), isTrue);
  });
  test('retry budget needs sustained progress, not a seek or ready event', () {
    final health = PlaybackHealth()..attempts = 2;
    health.stalled(sec(0), sec(0), sec(0));
    health.stalled(sec(20), sec(120), sec(120));
    expect(health.attempts, 2);
    for (var t = 2; t <= 16; t += 2) {
      health.stalled(sec(20 + t), sec(120 + t), sec(140));
    }
    expect(health.attempts, 0);
  });
  test(
    'lyric lookup handles seeking, intro, duplicate timestamps and empty lyrics',
    () {
      final lines = [
        for (final t in [3, 6, 6, 10])
          LyricLine(text: 'line', timestamp: sec(t)),
      ];
      expect(lyricIndexAt([], sec(0)), -1);
      expect(lyricIndexAt(lines, sec(0), preview: false), -1);
      expect(lyricIndexAt(lines, sec(0)), 0);
      expect(lyricIndexAt(lines, sec(10)), 3);
      expect(lyricIndexAt(lines, sec(6)), 2);
    },
  );
  test('native lyrics preserve milliseconds and separate translations', () {
    const song = MediaItem(
      id: 'file:///example.mp3',
      title: 'Test',
      artist: 'Artist',
    );
    final payload = encodeLyricInfo(song, [
      LyricLine(
        text: 'First',
        timestamp: const Duration(milliseconds: 61234),
        translation: '译文',
      ),
      LyricLine(text: 'Second', timestamp: sec(64)),
    ])!;
    final data = jsonDecode(payload);
    expect(data['lyric'], '[01:01.234]First\n[01:04.000]Second');
    expect(data['translation'], '[01:01.234]译文');
    expect(payload, isNot(contains('example.mp3')));
    expect(encodeLyricInfo(song, []), isNull);
    expect(
      encodeLyricInfo(song, [LyricLine(text: 'x' * 100000, timestamp: sec(0))]),
      isNull,
    );
  });
}
