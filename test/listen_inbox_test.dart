import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const mine = 123;
  const peer = {'userId': 456, 'nickname': '好友'};
  const duo =
      '邀请你一起听歌 https://st.music.163.com/listen-together/share/index.html?songId=99&roomId=abc_12&inviterId=';
  const multi =
      'https://st.music.163.com/listen-together/multishare/index.html?roomId=def_34&inviterUid=';
  Map row(Object msg) => {'fromUser': peer, 'lastMsg': msg};
  test(
    'official card uses encoded native parameters and filters outgoing messages',
    () {
      Map card(String key, int uid) => {
        'generalMsg': {
          'nativeUrl':
              'orpheus://listenTogether?' +
              Uri.encodeComponent('roomId=fixture_1&$key=$uid&showWindow=1'),
        },
      };
      final result = parseListenInbox([
        row(jsonEncode(card('inviterId', 456))),
        row(card('inviterUid', 456)),
        row(card('inviterId', mine)),
        {...row(card('inviterId', 456)), 'lastMsgFromId': mine},
        row({
          'generalMsg': {'nativeUrl': 'orpheus://listenTogether?%zz'},
        }),
      ], mine);
      expect(result.map((e) => e.multi), [false, true]);
    },
  );
  test(
    'peer conversation does not turn my outgoing links into incoming invitations',
    () {
      expect(
        parseListenInbox([
          row(jsonEncode({'msg': '${duo}123'})),
          row('${multi}123&isFLT=false'),
          row({'roomId': 'r', 'inviterId': 123}),
          row({
            'msg': '${multi}456',
            'fromUser': {'userId': '123'},
          }),
          {...row('${duo}456'), 'lastMsgFromId': 123},
          row({'msg': '${duo}456', 'toUserId': '456'}),
          {
            ...row('${duo}456'),
            'fromUser': {'userId': 123},
          },
        ], mine),
        isEmpty,
      );
    },
  );
  test(
    'nested room cards preserve sender checks and unrelated URLs are ignored',
    () {
      final card = {'roomId': 'sample_room', 'inviterUid': 456};
      final result = parseListenInbox([
        row({'data': card}),
        row({'data': card, 'fromId': mine}),
        row({
          'resource': {...card, 'inviterUid': mine},
        }),
        row('https://example.org/?roomId=bad&inviterId=456'),
        row({'roomId': 'ordinary'}),
      ], mine);
      expect(result.single.roomId, 'sample_room');
      expect(result.single.multi, true);
    },
  );
  test('mixed inbox keeps friend duo and multi invites only', () {
    final result = parseListenInbox([
      row(jsonEncode({'msg': '${duo}123'})),
      row(jsonEncode({'msg': '${duo}456', 'fromId': 456, 'toId': '123'})),
      row('${multi}456&isFLT=false'),
      row('hi'),
    ], mine);
    expect(result.map((i) => i.roomId), ['abc_12', 'def_34']);
    expect(result.map((i) => i.multi), [false, true]);
    expect(
      result.every((i) => i.inviterId == '456' && i.inviterName == '好友'),
      isTrue,
    );
    expect(parseListenInbox([row('${duo}456')], 0), isEmpty);
  });

  test('only recent incoming invites alert once per account', () {
    final now = DateTime.utc(2026);
    final alerts = ListenInviteAlerts();
    final items = parseListenInbox([
      row('${duo}456'),
      {...row('${duo}456'), 'lastMsgTime': now.millisecondsSinceEpoch - 301000},
      {...row('${multi}123'), 'lastMsgTime': now.millisecondsSinceEpoch},
      {
        ...row('${multi}456'),
        'lastMsgTime': now.millisecondsSinceEpoch ~/ 1000,
      },
    ], mine);
    expect(alerts.next(mine, items, now)?.multi, true);
    expect(alerts.next(mine, items, now), isNull);
    expect(alerts.next(789, items, now)?.multi, true);
  });

  test('setCookie resets currentUser and bumps sessionRevision immediately', () async {
    SharedPreferences.setMockInitialValues({});
    final api = NeteaseApiService();
    final beforeRev = api.sessionRevision.value;
    await api.setCookie('MUSIC_U=test_account_b');
    expect(api.currentUser, isNull);
    expect(api.sessionRevision.value, greaterThan(beforeRev));
    await api.clearSession();
    expect(api.hasCookie, isFalse);
    expect(api.currentUser, isNull);
  });
}
