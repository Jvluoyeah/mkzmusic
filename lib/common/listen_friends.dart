part of 'netease_api_service.dart';

typedef FriendPage = ({List<NeteaseUser> users, int? next});

FriendPage parseFriendPage(Map<String, dynamic> data, int uid, int offset) {
  if (data['code'] != 200 || data['follow'] is! List) {
    throw StateError('好友加载失败');
  }
  final rows = data['follow'] as List;
  final ids = <int>{uid};
  final friends = <NeteaseUser>[];
  for (final row in rows.whereType<Map>()) {
    if (row['mutual'] != true && row['mutual'] != 1 && row['followMe'] != true) {
      continue;
    }
    final id = int.tryParse('${row['userId']}') ?? 0;
    if (id <= 0 || !ids.add(id)) continue;
    friends.add(
      NeteaseUser.fromJson({...Map<String, dynamic>.from(row), 'userId': id}),
    );
  }
  final more = data['more'] ?? data['hasMore'] ?? (rows.length >= 100);
  return (
    users: friends,
    next: rows.isNotEmpty && (more == true || more == 1)
        ? offset + rows.length
        : null,
  );
}

extension ListenFriends on NeteaseApiService {
  Future<FriendPage> listenFriends(int uid, int offset) async {
    if (uid <= 0 || currentUser?.userId != uid || !hasCookie) {
      throw StateError('请先登录');
    }
    final args = {'limit': 100, 'offset': offset};
    final data = _useExternalServer
        ? await _getExternal(
            '/user/follows',
            params: {'uid': uid, ...args},
            withTimestamp: true,
          )
        : (await _postWeapi('/weapi/user/getfollows/$uid', {
            ...args,
            'order': true,
          })).$1;
    return parseFriendPage(data, uid, offset);
  }

  Future<bool> sendListenInvite(
    int uid,
    int recipient,
    String link,
  ) async {
    final uri = Uri.parse(link);
    if (currentUser?.userId != uid ||
        !hasCookie ||
        uid <= 0 ||
        recipient <= 0 ||
        recipient == uid ||
        uri.scheme != 'https' ||
        uri.host != 'st.music.163.com' ||
        !uri.path.startsWith('/listen-together/') ||
        (uri.queryParameters['roomId'] ?? '').isEmpty) {
      return false;
    }
    final msg = '邀请你一起听歌，点击加入房间 $link';
    final Map<String, dynamic> data;
    if (_useExternalServer) {
      final response = await _dio.post(
        '$_baseUrl/send/text',
        data: {
          'user_ids': '$recipient',
          'msg': msg,
          'cookie': _cookie,
          'timestamp': DateTime.now().millisecondsSinceEpoch,
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      data = _decodeJsonResponse(response.data);
    } else {
      data = (await _postWeapi('/weapi/msg/private/send', {
        'type': 'text',
        'msg': msg,
        'userIds': jsonEncode([recipient]),
      })).$1;
    }
    return data['code'] == 200 && data['success'] != false;
  }
}

Object? _inboxBody(Map row) {
  final value = row['lastMsg'];
  if (value is String) {
    try {
      return jsonDecode(value);
    } on FormatException {
      return value;
    }
  }
  return value;
}

DateTime _inboxTime(Map row, Object? body) {
  final msg = body is Map ? body : const {};
  final stamp =
      int.tryParse('${row['lastMsgTime'] ?? msg['time'] ?? row['time']}') ?? 0;
  final time = stamp > 0 && stamp < 10000000000 ? stamp * 1000 : stamp;
  return DateTime.fromMillisecondsSinceEpoch(
    time > 0 && time <= 8640000000000000 ? time : 0,
  );
}

List<IncomingListenInvite> parseListenInbox(Object? rows, int uid) {
  if (rows is! List || uid <= 0) return const [];
  final invites = <IncomingListenInvite>[];
  final roomPattern = RegExp(r'roomId=([\w-]+)');
  final inviterPattern = RegExp(r'inviter(?:Id|Uid)=(\d+)');
  String id(Object? value) {
    if (value is Map) value = value['userId'] ?? value['uid'];
    final n = int.tryParse('$value') ?? 0;
    return n > 0 ? '$n' : '';
  }

  for (final row in rows.whereType<Map>()) {
    final peer = row['fromUser'];
    if (peer is! Map || id(peer) == '$uid') continue;
    final body = _inboxBody(row);
    final msg = body is Map ? body : const {};
    final sender = id(
      msg['fromUser'] ??
          msg['fromUserId'] ??
          msg['fromId'] ??
          msg['senderId'] ??
          row['lastMsgFromUserId'] ??
          row['lastMsgFromId'] ??
          row['lastMsgFromUser'] ??
          row['fromUserId'],
    );
    final recipient = id(
      msg['toUser'] ??
          msg['toUserId'] ??
          msg['toId'] ??
          row['lastMsgToUserId'] ??
          row['toUserId'] ??
          row['toUser'],
    );
    if (sender == '$uid' ||
        (recipient.isNotEmpty && recipient != '$uid') ||
        msg['isSelf'] == true ||
        row['lastMsgFromMe'] == true) {
      continue;
    }

    final raw = body.toString().replaceAll('&amp;', '&');
    final payload =
        [
          msg,
          msg['data'],
          msg['resource'],
          msg['invite'],
          msg['content'],
        ].whereType<Map>().firstWhere(
          (m) =>
              m['roomId'] != null &&
              (m['inviterUid'] != null || m['inviterId'] != null),
          orElse: () => const {},
        );
    final card = msg['generalMsg'];
    String native = card is Map ? (card['nativeUrl'] ?? '').toString() : '';
    if (native.startsWith('orpheus:') && native.length < 16384) {
      try {
        native = Uri.decodeComponent(native);
      } on FormatException {
        continue;
      } on ArgumentError {
        continue;
      }
      if (!native.toLowerCase().contains('listentogether')) native = '';
    } else {
      native = '';
    }
    final linked = native.isNotEmpty
        ? native
        : RegExp(
                r'https?://(?:st[.])?music[.]163[.]com/listen-together/[^\s,}]+',
              ).firstMatch(raw)?.group(0) ??
              '';
    final room =
        roomPattern.firstMatch(linked)?.group(1) ??
        payload['roomId']?.toString() ??
        '';
    final inviter =
        inviterPattern.firstMatch(linked)?.group(1) ??
        id(payload['inviterId'] ?? payload['inviterUid']);
    if (!RegExp(r'^[\w-]{1,128}$').hasMatch(room) ||
        inviter.isEmpty ||
        inviter == '$uid' ||
        id(msg['inviterId'] ?? msg['inviterUid']) == '$uid') {
      continue;
    }

    invites.add(
      IncomingListenInvite(
        multi:
            linked.contains('inviterUid') ||
            raw.contains('inviterUid') ||
            raw.contains('/multishare/') ||
            raw.contains('多人一起听'),
        roomId: room,
        inviterId: inviter,
        inviterName: (peer['nickname'] ?? '好友').toString(),
        inviterAvatar: normalizeMusicImageUrl(
          (peer['avatarUrl'] ?? '').toString(),
        ),
        message:
            (msg['msg'] ?? msg['title'] ?? (body is String ? body : '邀请你一起听歌'))
                .toString(),
        time: _inboxTime(row, body),
      ),
    );
  }
  return invites;
}

class ListenInviteAlerts {
  final _seen = <(int, String, String, int), DateTime>{};
  static const lifetime = Duration(minutes: 5);

  IncomingListenInvite? next(
    int uid,
    List<IncomingListenInvite> items,
    DateTime now,
  ) {
    _seen.removeWhere((_, time) => now.difference(time) > lifetime);
    for (final item in items) {
      final age = now.difference(item.time);
      if (uid <= 0 ||
          item.inviterId == '$uid' ||
          age > lifetime ||
          age < const Duration(seconds: -30)) {
        continue;
      }
      final key = (
        uid,
        item.roomId,
        item.inviterId,
        item.time.millisecondsSinceEpoch,
      );
      if (_seen.containsKey(key)) continue;
      _seen[key] = item.time;
      return item;
    }
    return null;
  }
}
