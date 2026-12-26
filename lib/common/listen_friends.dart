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

  Future<Map<String, dynamic>> privateMessageHistory(
    int peerUid, {
    int limit = 10,
  }) async {
    if (peerUid <= 0 || !hasCookie) {
      return const {'code': 400, 'msgs': []};
    }
    if (_useExternalServer) {
      return _getExternal(
        '/msg/private/history',
        params: {'uid': peerUid, 'limit': limit},
        withTimestamp: true,
      );
    }
    final (res, _) = await _postWeapi('/weapi/msg/private/history', {
      'userId': peerUid,
      'limit': limit,
      'time': 0,
      'total': 'true',
    });
    return res;
  }
}

typedef ListenInboxCandidate = ({
  IncomingListenInvite invite,
  int peerUid,
  bool senderVerified,
});

Object? _decodeMsgBody(Object? value) {
  if (value is String) {
    try {
      return jsonDecode(value);
    } on FormatException {
      return value;
    }
  }
  return value;
}

Object? _inboxBody(Map row) => _decodeMsgBody(row['lastMsg']);

DateTime _inboxTime(Map row, Object? body) {
  final msg = body is Map ? body : const {};
  final stamp =
      int.tryParse('${row['lastMsgTime'] ?? msg['time'] ?? row['time']}') ?? 0;
  final time = stamp > 0 && stamp < 10000000000 ? stamp * 1000 : stamp;
  return DateTime.fromMillisecondsSinceEpoch(
    time > 0 && time <= 8640000000000000 ? time : 0,
  );
}

String _uidString(Object? value) {
  if (value is Map) value = value['userId'] ?? value['uid'];
  final n = int.tryParse('$value') ?? 0;
  return n > 0 ? '$n' : '';
}

({bool multi, String roomId, String inviterId, String message})?
_extractInviteFromBody(Object? body, int selfUid) {
  final msg = body is Map ? body : const {};
  final raw = body.toString().replaceAll('&amp;', '&');
  final roomPattern = RegExp(r'roomId=([\w-]+)');
  final inviterPattern = RegExp(r'inviter(?:Id|Uid)=(\d+)');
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
      return null;
    } on ArgumentError {
      return null;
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
      _uidString(payload['inviterId'] ?? payload['inviterUid']);
  if (!RegExp(r'^[\w-]{1,128}$').hasMatch(room) ||
      inviter.isEmpty ||
      inviter == '$selfUid' ||
      _uidString(msg['inviterId'] ?? msg['inviterUid']) == '$selfUid') {
    return null;
  }
  return (
    multi:
        linked.contains('inviterUid') ||
        raw.contains('inviterUid') ||
        raw.contains('/multishare/') ||
        raw.contains('多人一起听'),
    roomId: room,
    inviterId: inviter,
    message:
        (msg['msg'] ?? msg['title'] ?? (body is String ? body : '邀请你一起听歌'))
            .toString(),
  );
}

List<ListenInboxCandidate> parseListenInboxCandidates(Object? rows, int uid) {
  if (rows is! List || uid <= 0) return const [];
  final candidates = <ListenInboxCandidate>[];

  for (final row in rows.whereType<Map>()) {
    final peer = row['fromUser'];
    if (peer is! Map) continue;
    final peerUidStr = _uidString(peer);
    final peerUid = int.tryParse(peerUidStr) ?? 0;
    if (peerUid <= 0 || peerUid == uid) continue;

    final body = _inboxBody(row);
    final msg = body is Map ? body : const {};
    final sender = _uidString(
      msg['fromUser'] ??
          msg['fromUserId'] ??
          msg['fromId'] ??
          msg['senderId'] ??
          row['lastMsgFromUserId'] ??
          row['lastMsgFromId'] ??
          row['lastMsgFromUser'] ??
          row['fromUserId'],
    );
    final recipient = _uidString(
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

    final parsed = _extractInviteFromBody(body, uid);
    if (parsed == null) continue;

    candidates.add((
      peerUid: peerUid,
      senderVerified: sender.isNotEmpty && sender != '$uid',
      invite: IncomingListenInvite(
        multi: parsed.multi,
        roomId: parsed.roomId,
        inviterId: parsed.inviterId,
        inviterName: (peer['nickname'] ?? '好友').toString(),
        inviterAvatar: normalizeMusicImageUrl(
          (peer['avatarUrl'] ?? '').toString(),
        ),
        message: parsed.message,
        time: _inboxTime(row, body),
      ),
    ));
  }
  return candidates;
}

List<IncomingListenInvite> parseListenInbox(Object? rows, int uid) =>
    parseListenInboxCandidates(rows, uid).map((c) => c.invite).toList();

/// Extracts verified incoming invitations from `/weapi/msg/private/history`
/// messages for a single conversation, strictly requiring `fromUser == peerUid`
/// and `toUser == selfUid` so self-sent messages (even when forwarding another
/// member's `inviterUid`) are never misclassified as incoming invites.
List<IncomingListenInvite> parsePrivateHistoryInvites(
  Object? rows, {
  required int selfUid,
  required int peerUid,
  String peerName = '好友',
  String peerAvatar = '',
}) {
  if (rows is! List || selfUid <= 0 || peerUid <= 0 || peerUid == selfUid) {
    return const [];
  }
  final byRoom = <String, IncomingListenInvite>{};
  for (final row in rows.whereType<Map>()) {
    final fromId = _uidString(row['fromUser'] ?? row['fromUserId']);
    final toId = _uidString(row['toUser'] ?? row['toUserId']);
    if (fromId != '$peerUid' || (toId.isNotEmpty && toId != '$selfUid')) {
      continue;
    }
    final body = _decodeMsgBody(row['msg'] ?? row['lastMsg']);
    final parsed = _extractInviteFromBody(body, selfUid);
    if (parsed == null) continue;
    final fromUser = row['fromUser'] is Map ? row['fromUser'] as Map : const {};
    final nickname = (fromUser['nickname'] ?? peerName).toString().trim();
    final avatarRaw = (fromUser['avatarUrl'] ?? '').toString().trim();
    final time = _inboxTime(row, body);
    final invite = IncomingListenInvite(
      multi: parsed.multi,
      roomId: parsed.roomId,
      inviterId: parsed.inviterId,
      inviterName: nickname.isNotEmpty ? nickname : peerName,
      inviterAvatar: avatarRaw.isNotEmpty
          ? normalizeMusicImageUrl(avatarRaw)
          : peerAvatar,
      message: parsed.message,
      time: time,
    );
    final key = '${invite.roomId}:${invite.inviterId}';
    final existing = byRoom[key];
    if (existing == null || invite.time.isAfter(existing.time)) {
      byRoom[key] = invite;
    }
  }
  final result = byRoom.values.toList()
    ..sort((a, b) => b.time.compareTo(a.time));
  return result;
}

/// Resolves verified incoming listen-together invitations from `/msg/private`
/// conversation summaries. Because NetEase's conversation summary (`lastMsg`)
/// does not identify whether the last message was sent by self or peer, any
/// unverified candidate is confirmed via `/msg/private/history` and fails
/// closed if history verification fails.
Future<List<IncomingListenInvite>> resolveIncomingListenInvites(
  Object? inboxRows,
  int uid,
  Future<Object?> Function(int peerUid) fetchHistory,
) async {
  final candidates = parseListenInboxCandidates(inboxRows, uid);
  if (candidates.isEmpty) return const [];

  final verified = <IncomingListenInvite>[];
  final pendingByPeer = <int, ListenInboxCandidate>{};
  for (final candidate in candidates) {
    if (candidate.senderVerified) {
      verified.add(candidate.invite);
    } else {
      pendingByPeer.putIfAbsent(candidate.peerUid, () => candidate);
    }
  }

  if (pendingByPeer.isNotEmpty) {
    final entries = pendingByPeer.entries.take(10).toList();
    final histories = await Future.wait(
      entries.map((entry) async {
        try {
          final rows = await fetchHistory(entry.key);
          return parsePrivateHistoryInvites(
            rows,
            selfUid: uid,
            peerUid: entry.key,
            peerName: entry.value.invite.inviterName,
            peerAvatar: entry.value.invite.inviterAvatar,
          );
        } catch (_) {
          // Fail closed: never surface an unverified summary that might be
          // an outgoing invite sent by the current user.
          return const <IncomingListenInvite>[];
        }
      }),
    );
    for (final list in histories) {
      verified.addAll(list);
    }
  }

  final deduped = <String, IncomingListenInvite>{};
  for (final invite in verified) {
    final key = '${invite.inviterName}:${invite.roomId}:${invite.inviterId}';
    final existing = deduped[key];
    if (existing == null || invite.time.isAfter(existing.time)) {
      deduped[key] = invite;
    }
  }
  final result = deduped.values.toList()
    ..sort((a, b) => b.time.compareTo(a.time));
  return result;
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
