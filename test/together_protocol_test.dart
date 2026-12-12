import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/together_invite.dart';
import 'package:mikazsukis_playlist/common/together_protocol.dart';

void main() {
  test('escaped official duo share resolves via HTTPS without cookies', () async {
    final link = await TogetherInvite.parse(
      r'一起听 https\://163cn.tv/abc (@网易云音乐)',
      redirect: (uri) async {
        expect(uri.toString(), 'https://163cn.tv/abc');
        return Uri.parse(
          'https://st.music.163.com/listen-together/share/?songId=9&roomId=abc_1&inviterId=4',
        );
      },
    );
    expect(link!.multi, false);
    expect(link.songId, '9');
    expect(link.inviter, '4');
    expect(link.roomId, 'abc_1');
    expect((await TogetherInvite.parse(link.url.toString()))?.roomId, 'abc_1');
  });
  test('official multi link roundtrip', () async {
    final input =
        r'听歌 https\://st.music.163.com/listen-together/multishare/index.html?roomId=xyz_123&inviterUid=23&isFLT=false (@网易云音乐)';
    final link = await TogetherInvite.parse(input);
    expect(link!.multi, true);
    expect(link.url.path, '/listen-together/multishare/index.html');
    expect(link.url.queryParameters, {
      'isFLT': 'false',
      'inviterUid': '23',
      'roomId': 'xyz_123',
    });
  });
  test('rejects unrelated hosts and redirect cycles', () async {
    expect(
      await TogetherInvite.parse(
        'https://st.music.163.com.invalid/path?roomId=1&inviterUid=2',
      ),
      isNull,
    );
    var count = 0;
    expect(
      await TogetherInvite.parse(
        'https://163cn.tv/id',
        redirect: (u) async {
          count++;
          return u;
        },
      ),
      isNull,
    );
    expect(count, 3);
    expect(
      await TogetherInvite.parse(
        'https://163cn.tv/id',
        redirect: (u) async =>
            Uri.parse('https://invalid.test/?roomId=a&inviterId=1'),
      ),
      isNull,
    );
  });
  test(
    'duo result array and command sequence do not rewind on repeated poll',
    () {
      final d = {
        'playCommand': {
          'targetSongId': '42',
          'userId': 3,
          'progress': 10000,
          'serverSeq': 5,
          'playStatus': 'PAUSE',
        },
        'playlist': {
          'displayList': {
            'result': ['42', 'file:///local', 7, '0'],
          },
        },
      };
      expect(RoomPlayback.playlist(d), ['42', '7']);
      final live = RoomPlayback.duo(d)!;
      expect(live.owner, '3');
      final clock = RoomClock();
      expect(clock.accept(live, multi: false), true);
      expect(clock.accept(live, multi: false), false);
      expect(
        clock.accept(const RoomPlayback('2', 0, true, 4), multi: false),
        false,
      );
      expect(clock.position, 10000);
      expect(clock.current!.playing, false);
      expect(
        clock.accept(const RoomPlayback('2', 2, true, 6), multi: false),
        true,
      );
    },
  );
  test('multi snapshot and heartbeat use playedTime and songBizId', () {
    final d = {
      'roomPlaySongInfo': {
        'playSong': {'songId': 1, 'songBizId': 12},
        'playedTime': 45100,
        'version': 23,
      },
    };
    final live = RoomPlayback.multi(d)!;
    expect(RoomPlayback.multi({'multiLtRoomSnapshot': d})!.key, live.key);
    expect(live.position, 45100);
    expect(live.biz, '12');
    final queue = RoomTrack.waiting({
      'songLists': [
        for (final id in [12, 13, 13, 14])
          {
            'songInfo': {
              'resourceId': 1,
              'bizId': id,
              'title': '曲目',
              'artistName': ['甲', '乙'],
            },
          },
      ],
    }, live.biz);
    expect(queue.map((e) => e.biz), ['13', '14']);
    expect(queue.first.artist, '甲 / 乙');
  });
  test('duo late join compensates command age, except when paused', () {
    final clock = RoomClock();
    clock.accept(
      const RoomPlayback('1', 6125, true, 1797077732961),
      multi: false,
      nowMs: 1797077762961,
    );
    expect(clock.position, closeTo(36125, 100));
    clock.accept(
      const RoomPlayback('1', 6125, false, 1797077732962),
      multi: false,
      nowMs: 1797077762961,
    );
    expect(clock.position, 6125);
  });
}
