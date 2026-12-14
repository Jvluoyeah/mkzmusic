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
