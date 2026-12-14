import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/fm_buffer.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';

void main() {
  List<MediaItem> batch(int start) =>
      List.generate(3, (i) => MediaItem(id: '${start + i}', title: 'Song'));
  test(
    'FM adds unique pages at startup and as the listener advances',
    () async {
      final songs = batch(1);
      var current = 0;
      var start = 1;
      final buffer = FmBuffer(
        fetch: () async => batch(start += 2),
        queue: () => songs,
        index: () => current,
        append: (s) async => songs.addAll(s),
        active: () => true,
      );
      await buffer.refill();
      expect(songs.length, 11);
      expect(songs.map((s) => s.id).toSet().length, 11);
      current = 7;
      await buffer.refill();
      expect(songs.length, 17);
      expect(songs[7].id, '8');
    },
  );
  test(
    'concurrent skips share one request and replacement drops stale songs',
    () async {
      final songs = batch(1);
      final pending = Completer<List<MediaItem>>();
      var calls = 0;
      final buffer = FmBuffer(
        fetch: () {
          calls++;
          return pending.future;
        },
        queue: () => songs,
        index: () => 2,
        append: (s) async => songs.addAll(s),
        active: () => true,
      );
      final a = buffer.refill();
      final b = buffer.refill();
      buffer.cancel();
      pending.complete(batch(4));
      await Future.wait([a, b]);
      expect(calls, 1);
      expect(songs.length, 3);
    },
  );
  test('duplicates and empty pages terminate', () async {
    final songs = batch(1);
    var calls = 0;
    final buffer = FmBuffer(
      fetch: () async {
        calls++;
        return batch(1);
      },
      queue: () => songs,
      index: () => 2,
      append: (s) async => songs.addAll(s),
      active: () => true,
    );
    await buffer.refill();
    expect(calls, 2);
    expect(songs.length, 3);
  });
  test(
    'friends exclude self, duplicates and one-way follows while paging raw rows',
    () {
      final page = parseFriendPage(
        {
          'code': 200,
          'more': true,
          'follow': [
            {'userId': 12, 'mutual': true},
            {'userId': 13, 'followed': true},
            {'userId': '14', 'mutual': true},
            {'userId': 14, 'mutual': 1},
            {'userId': 15, 'followMe': true},
          ],
        },
        12,
        100,
      );
      expect(page.next, 105);
      expect(page.users.map((u) => u.userId), [14, 15]);
      expect(() => parseFriendPage({'code': 403}, 12, 0), throwsStateError);
    },
  );
}
