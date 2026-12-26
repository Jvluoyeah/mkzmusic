int _number(dynamic n) => int.tryParse('$n') ?? 0;
String cloudId(dynamic id) => _number(id) > 0 ? '$id' : '';

String _firstText(Iterable<dynamic> candidates) {
  for (final raw in candidates) {
    final text = (raw ?? '').toString().trim();
    if (text.isNotEmpty) return text;
  }
  return '';
}

String _extractRcmdUid(Map item, Map info) {
  final userInfo =
      item['userInfo'] ??
      item['rcmdUser'] ??
      item['recommendUser'] ??
      item['user'] ??
      info['userInfo'] ??
      info['user'];
  final userMap = userInfo is Map ? userInfo : null;
  for (final candidate in [
    item['rcmdUid'],
    item['songRcmdUid'],
    userMap?['userId'],
    userMap?['uid'],
    info['rcmdUid'],
    info['songRcmdUid'],
  ]) {
    final uid = cloudId(candidate);
    if (uid.isNotEmpty) return uid;
  }
  return '';
}

String _extractRcmdNickname(Map item, Map info) {
  final userInfo =
      item['userInfo'] ??
      item['rcmdUser'] ??
      item['recommendUser'] ??
      item['user'] ??
      info['userInfo'] ??
      info['user'];
  final userMap = userInfo is Map ? userInfo : null;
  return _firstText([
    item['nickname'],
    item['rcmdNickname'],
    item['rcmdUserName'],
    userMap?['nickname'],
    userMap?['name'],
    info['nickname'],
    info['rcmdNickname'],
  ]);
}

class RoomTrack {
  final String id, biz, title, artist;
  final int votes;
  final bool voted;
  final String rcmdUid;
  final String rcmdNickname;

  const RoomTrack(
    this.id,
    this.biz,
    this.title,
    this.artist, {
    this.votes = 0,
    this.voted = false,
    this.rcmdUid = '',
    this.rcmdNickname = '',
  });

  bool canBeRemovedBy(String? userId) {
    final uid = cloudId(userId);
    return uid.isNotEmpty && biz != '0' && biz.isNotEmpty && rcmdUid == uid;
  }

  RoomTrack asVoted(int minimum) => RoomTrack(
    id,
    biz,
    title,
    artist,
    voted: true,
    votes: votes < minimum ? minimum : votes,
    rcmdUid: rcmdUid,
    rcmdNickname: rcmdNickname,
  );

  static ({bool more, String cursor}) queuePage(Map data) {
    final page = data['page'];
    if (page is! Map) return (more: false, cursor: '');
    final more = page['more'] == true || page['hasMore'] == true;
    final cursor = (page['cursor'] ?? '').toString().trim();
    return (more: more && cursor.isNotEmpty, cursor: cursor);
  }

  static RoomTrack? playingTrack(Map data, String liveBiz) {
    for (final item in (data['songLists'] as List? ?? []).whereType<Map>()) {
      final info = item['songInfo'];
      if (info is! Map) continue;
      final biz = '${info['bizId'] ?? 0}';
      if (item['playing'] == true || (liveBiz != '0' && biz == liveBiz)) {
        final track = fromMap(
          info,
          uped: item['uped'] == true,
          rcmdUid: _extractRcmdUid(item, info),
          rcmdNickname: _extractRcmdNickname(item, info),
        );
        if (track.id.isNotEmpty) return track;
      }
    }
    return null;
  }

  static List<RoomTrack> waiting(
    Map data,
    String liveBiz, {
    Set<String>? seenBiz,
  }) {
    final seen = seenBiz ?? <String>{if (liveBiz != '0') liveBiz};
    if (liveBiz != '0') {
      seen.add(liveBiz);
    }
    return [
          for (final item
              in (data['songLists'] as List? ?? []).whereType<Map>())
            if (item['playing'] != true &&
                item['playEnd'] != true &&
                item['songInfo'] is Map)
              fromMap(
                item['songInfo'],
                uped: item['uped'] == true,
                rcmdUid: _extractRcmdUid(item, item['songInfo'] as Map),
                rcmdNickname: _extractRcmdNickname(
                  item,
                  item['songInfo'] as Map,
                ),
              ),
        ]
        .where((t) => t.id.isNotEmpty && (t.biz == '0' || seen.add(t.biz)))
        .toList();
  }

  static RoomTrack fromMap(
    Map info, {
    bool uped = false,
    String rcmdUid = '',
    String rcmdNickname = '',
  }) {
    final artists = info['artistName'];
    return RoomTrack(
      cloudId(info['resourceId']),
      '${info['bizId'] ?? 0}',
      '${info['title'] ?? ''}',
      artists is List ? artists.join(' / ') : '${artists ?? ''}',
      votes: _number(info['upCnt']),
      voted: uped || info['uped'] == true,
      rcmdUid: cloudId(rcmdUid),
      rcmdNickname: rcmdNickname.trim(),
    );
  }
}

class RoomPlayback {
  final String song, biz, owner;
  final int position, seq;
  final bool playing;
  const RoomPlayback(
    this.song,
    this.position,
    this.playing,
    this.seq, {
    this.biz = '0',
    this.owner = '',
  });
  static RoomPlayback? multi(Map data) {
    final info =
        data['roomPlaySongInfo'] ??
        data['multiLtRoomSnapshot']?['roomPlaySongInfo'];
    if (info is! Map) return null;
    final live = info['playSong'];
    final id = cloudId(live?['songId']);
    if (id.isEmpty) return null;
    return RoomPlayback(
      id,
      _number(info['playedTime']),
      true,
      _number(info['version']),
      biz: '${live['songBizId'] ?? 0}',
      owner: cloudId(live['songRcmdUid'] ?? live['rcmdUid']),
    );
  }

  static RoomPlayback? duo(Map data) {
    final command = data['playCommand'];
    if (command is! Map) return null;
    final id = cloudId(command['targetSongId']);
    if (id.isEmpty) return null;
    return RoomPlayback(
      id,
      _number(command['progress']),
      command['playStatus'] != 'PAUSE',
      _number(command['serverSeq']),
      owner: '${command['userId'] ?? ''}',
    );
  }

  static List<String> playlist(Map data) {
    final list = (data['playlist'] ?? data)['displayList'];
    final ids = list is Map ? list['result'] ?? list['ids'] : list;
    return ids is List
        ? ids.map(cloudId).where((id) => id.isNotEmpty).toList()
        : [];
  }

  String get key => '$song:$biz:$seq:$owner:$playing:$position';
}

class RoomClock {
  final Stopwatch _elapsed = Stopwatch()..start();
  RoomPlayback? current;
  int _ageAtReceipt = 0;
  // Duo serverSeq is the timestamp of the last control command, not a
  // continuously updated playhead. Multi playedTime is already current.
  int get position =>
      (current?.position ?? 0) +
      _ageAtReceipt +
      (current?.playing == true ? _elapsed.elapsedMilliseconds : 0);
  bool accept(RoomPlayback next, {required bool multi, int? nowMs}) {
    final last = current;
    if (last != null) {
      if (!multi && next.seq > 0 && next.seq < last.seq) return false;
      if (!multi && next.key == last.key) return false;
    }
    final age = (nowMs ?? DateTime.now().millisecondsSinceEpoch) - next.seq;
    _ageAtReceipt =
        !multi &&
            next.playing &&
            next.seq > 1000000000000 &&
            age > 0 &&
            age < 3600000
        ? age
        : 0;
    current = next;
    _elapsed.reset();
    return true;
  }
}
