int _number(dynamic n) => int.tryParse('$n') ?? 0;
String cloudId(dynamic id) => _number(id) > 0 ? '$id' : '';

class RoomTrack {
  final String id, biz, title, artist;
  final int votes;
  final bool voted;
  const RoomTrack(
    this.id,
    this.biz,
    this.title,
    this.artist, {
    this.votes = 0,
    this.voted = false,
  });
  RoomTrack asVoted(int minimum) => RoomTrack(
    id,
    biz,
    title,
    artist,
    voted: true,
    votes: votes < minimum ? minimum : votes,
  );
  static List<RoomTrack> waiting(Map data, String liveBiz) {
    final seen = <String>{if (liveBiz != '0') liveBiz};
    return [
          for (final item
              in (data['songLists'] as List? ?? []).whereType<Map>())
            if (item['playing'] != true &&
                item['playEnd'] != true &&
                item['songInfo'] is Map)
              fromMap(item['songInfo'], uped: item['uped'] == true),
        ]
        .where((t) => t.id.isNotEmpty && (t.biz == '0' || seen.add(t.biz)))
        .toList();
  }

  static RoomTrack fromMap(Map info, {bool uped = false}) {
    final artists = info['artistName'];
    return RoomTrack(
      cloudId(info['resourceId']),
      '${info['bizId'] ?? 0}',
      '${info['title'] ?? ''}',
      artists is List ? artists.join(' / ') : '${artists ?? ''}',
      votes: _number(info['upCnt']),
      voted: uped || info['uped'] == true,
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
