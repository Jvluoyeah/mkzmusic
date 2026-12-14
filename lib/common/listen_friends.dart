part of 'netease_api_service.dart';

typedef FriendPage = ({List<NeteaseUser> users, int? next});

FriendPage parseFriendPage(Map<String, dynamic> data, int uid, int offset) {
  if (data['code'] != 200 || data['follow'] is! List)
    throw StateError('好友加载失败');
  final rows = data['follow'] as List;
  final ids = <int>{uid};
  final friends = <NeteaseUser>[];
  for (final row in rows.whereType<Map>()) {
    if (row['mutual'] != true && row['mutual'] != 1 && row['followMe'] != true)
      continue;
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
    if (uid <= 0 || currentUser?.userId != uid || !hasCookie)
      throw StateError('请先登录');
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

  Future<bool> sendListenInvite(int uid, int recipient, String link) async {
    final uri = Uri.parse(link);
    if (currentUser?.userId != uid ||
        !hasCookie ||
        uid <= 0 ||
        recipient <= 0 ||
        recipient == uid ||
        uri.scheme != 'https' ||
        uri.host != 'st.music.163.com' ||
        !uri.path.startsWith('/listen-together/') ||
        (uri.queryParameters['roomId'] ?? '').isEmpty)
      return false;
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

/// A conversation's fromUser can be the peer even when we sent lastMsg.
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
    Object? body = row['lastMsg'];
    if (body is String) {
      try {
        body = jsonDecode(body);
      } on FormatException {
        // Some servers return plain share text.
      }
    }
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
        row['lastMsgFromMe'] == true)
      continue;

    final raw = body.toString();
    final room =
        roomPattern.firstMatch(raw)?.group(1) ??
        msg['roomId']?.toString() ??
        '';
    final inviter =
        inviterPattern.firstMatch(raw)?.group(1) ??
        id(msg['inviterId'] ?? msg['inviterUid']);
    if (room.isEmpty || inviter == '$uid') continue;
    final source = inviter.isNotEmpty
        ? inviter
        : sender.isNotEmpty
        ? sender
        : id(peer);
    if (source.isEmpty) continue;
    final time = int.tryParse('${row['lastMsgTime']}') ?? 0;
    invites.add(
      IncomingListenInvite(
        multi:
            raw.contains('inviterUid') ||
            raw.contains('/multishare/') ||
            raw.contains('多人一起听'),
        roomId: room,
        inviterId: source,
        inviterName: (peer['nickname'] ?? '好友').toString(),
        inviterAvatar: normalizeMusicImageUrl(
          (peer['avatarUrl'] ?? '').toString(),
        ),
        message:
            (msg['msg'] ?? msg['title'] ?? (body is String ? body : '邀请你一起听歌'))
                .toString(),
        time: time > 0 && time <= 8640000000000000
            ? DateTime.fromMillisecondsSinceEpoch(time)
            : DateTime.now(),
      ),
    );
  }
  return invites;
}
