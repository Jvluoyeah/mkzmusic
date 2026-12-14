import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';

void main() {
  const mine = 123;
  const peer = {'userId': 456, 'nickname': '好友'};
  const duo =
      '邀请你一起听歌 https://st.music.163.com/listen-together/share/index.html?songId=99&roomId=abc_12&inviterId=';
  const multi =
      'https://st.music.163.com/listen-together/multishare/index.html?roomId=def_34&inviterUid=';
  Map row(Object msg) => {'fromUser': peer, 'lastMsg': msg};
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
}
