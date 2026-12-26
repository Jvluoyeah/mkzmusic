import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/listen_together_service.dart';

class _Api extends Fake implements NeteaseApiService {
  bool reject = false;
  @override
  Future<Map<String, dynamic>> multiListenLeave(String roomId) async {
    if (offline) throw TimeoutException('offline');
    return {'code': reject ? 500 : 200};
  }

  @override
  Future<Map<String, dynamic>> multiListenChatSend({
    required String chatRoomId,
    required String roomId,
    required String text,
  }) async => {
    'code': 200,
    'data': {'success': !reject},
  };
  bool offline = false, wrongRoom = false;
  bool failQueueRefresh = false;
  bool multi = false;
  int adds = 0, votes = 0, removes = 0;
  int? addFailedCode;
  String? addFailedMsg;
  int? removeFailedCode;
  String? removeFailedMsg;
  int playSongRcmdUid = 4;
  Map<String, Map<String, dynamic>>? queuePages;
  final removedBizIds = <String>[];
  Completer<Map<String, dynamic>>? createGate;
  @override
  bool hasCookie = true;
  @override
  Future<Map<String, dynamic>> multiListenQueue(
    String roomId, {
    String cursor = '',
    int size = 30,
  }) async {
    if (failQueueRefresh) throw TimeoutException('queue refresh failed');
    if (queuePages != null) {
      return queuePages![cursor] ??
          {
            'code': 200,
            'data': {'songLists': const [], 'page': {'more': false, 'cursor': ''}},
          };
    }
    return {
      'code': 200,
      'data': {
        'songLists': [
          {
            'playing': true,
            'rcmdUid': playSongRcmdUid,
            'nickname': playSongRcmdUid == 4 ? '夏_空' : '',
            'songInfo': {'resourceId': int.parse(song), 'bizId': biz},
          },
          if (!removedBizIds.contains('110'))
            {
              'rcmdUid': 3,
              'nickname': 'A',
              'songInfo': {
                'resourceId': 20,
                'bizId': 110,
                'title': 'Track 20',
                'upCnt': 3,
              },
            },
        ],
        'page': {'more': false, 'cursor': ''},
      },
    };
  }
  @override
  Future<Map<String, dynamic>> multiListenAddSong({
    required String roomId,
    required String songId,
  }) async {
    adds++;
    if (addFailedCode != null) {
      return {
        'code': 200,
        'data': {
          'failedCode': addFailedCode,
          'failedMsg': addFailedMsg ?? '待播歌曲数量已达上限',
        },
      };
    }
    return {'code': 200};
  }

  @override
  Future<Map<String, dynamic>> multiListenUpSong({
    required String roomId,
    required String songId,
    required String bizId,
  }) async {
    votes++;
    return {
      'code': 200,
      'data': {'success': songId == '20' && bizId == '110'},
    };
  }

  @override
  Future<Map<String, dynamic>> multiListenRemoveSong({
    required String roomId,
    required String songId,
    required String bizId,
  }) async {
    removes++;
    if (offline) throw TimeoutException('offline');
    if (reject || removeFailedCode != null) {
      return {
        'code': 200,
        'data': {
          'result': false,
          if (removeFailedCode != null) 'failedCode': removeFailedCode,
          if (removeFailedMsg != null) 'failedMsg': removeFailedMsg,
        },
      };
    }
    removedBizIds.add(bizId);
    return {
      'code': 200,
      'data': {'failedCode': 0, 'result': true},
    };
  }

  int biz = 100;
  int elapsed = 90000;

  @override
  Future<Map<String, dynamic>> multiListenJoin({
    required String roomId,
    required String inviterUid,
  }) async {
    multi = true;
    return {
      'code': 200,
      'data': {'roomId': roomId, 'chatRoomId': 'chat'},
    };
  }

  @override
  Future<Map<String, dynamic>> multiListenHeartbeat(String roomId) async {
    polls++;
    return {
      'code': 200,
      'data': {
        'roomPlaySongInfo': {
          'playedTime': elapsed,
          'version': polls,
          'playSong': {
            'songId': song,
            'songBizId': biz,
            'songRcmdUid': playSongRcmdUid,
          },
        },
      },
    };
  }

  String song = '9';
  bool playing = true;
  int seq = 1;
  int polls = 0;
  int writes = 0;
  bool hasGuest = false;
  int owner = 4;
  final commands = <(String, int)>[];
  @override
  Future<Map<String, dynamic>> listenTogetherCreateRoom() async {
    if (createGate != null) return createGate!.future;
    return {
      'code': 200,
      'data': {'roomId': 'room'},
    };
  }
  @override
  Future<Map<String, dynamic>> listenTogetherSyncPlaylist({
    required String roomId,
    required int userId,
    required int version,
    required List<String> songIds,
  }) async => {'code': 200};
  @override
  Future<Map<String, dynamic>> listenTogetherPlayCommand({
    required String roomId,
    required String commandType,
    required int progressMs,
    required String playStatus,
    required String formerSongId,
    required String targetSongId,
    required int clientSeq,
  }) async {
    commands.add((commandType, progressMs));
    return {'code': 200};
  }

  Completer<Map<String, dynamic>>? latency;
  @override
  Future<Map<String, dynamic>> multiListenStatus() async => {
    'code': 200,
    'data': {'success': false},
  };
  @override
  NeteaseUser get currentUser =>
      const NeteaseUser(userId: 3, nickname: 'A', avatarUrl: '');
  @override
  Future<Map<String, dynamic>> listenTogetherAccept({
    required String roomId,
    required String inviterId,
  }) async => {'code': 200};
  @override
  Future<Map<String, dynamic>> listenTogetherStatus() async => {
    'code': 200,
    'data': {
      'inRoom': true,
      'roomInfo': {
        'roomId': wrongRoom ? 'old' : 'room',
        'roomType': multi ? 'MULTI_MATCH_SONG' : 'FRIEND',
        'roomUsers': [
          {'userId': 3},
          if (hasGuest) {'userId': 4},
        ],
      },
    },
  };
  @override
  Future<Map<String, dynamic>> listenTogetherGetPlaylist(String room) async {
    polls++;
    if (offline) throw TimeoutException('test');
    if (latency != null) return latency!.future;
    return {
      'code': 200,
      'data': {
        'playCommand': {
          'targetSongId': song,
          'serverSeq': seq,
          'progress': 12000,
          'playStatus': playing ? 'PLAY' : 'PAUSE',
          'userId': owner,
        },
        'playlist': {
          'displayList': {
            'result': ['9', '10'],
          },
        },
      },
    };
  }

  @override
  Future<Map<String, dynamic>> listenTogetherHeartbeat({
    required String roomId,
    required String songId,
    required String playStatus,
    required int progressMs,
  }) async => {'code': 200};
  @override
  Future<Map<String, dynamic>> listenTogetherEnd(String roomId) async => {
    'code': 200,
  };
  @override
  Future<List<MediaItem>> songDetailsByIds(List<String> ids) async => [
    for (final id in ids) MediaItem(id: id, title: id),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) {
    writes++;
    return super.noSuchMethod(invocation);
  }
}

class _Player extends BaseAudioHandler implements MikazsukiMusicHandler {
  @override
  void Function(String)? roomControl;
  @override
  Future<void> Function()? roomNext;
  @override
  Future<void> Function(String)? roomRequest;
  @override
  bool get switchingTrack => false;
  @override
  Duration currentPosition = Duration.zero;
  @override
  Duration get currentDuration => const Duration(seconds: 92);
  int loads = 0, resumes = 0, seeks = 0;

  @override
  Future<void> play() async {
    resumes++;
    playbackState.add(playbackState.value.copyWith(playing: true));
  }

  @override
  Future<void> updateQueue(
    List<MediaItem> tracks, {
    int index = 0,
    String queueName = '',
    bool save = true,
    bool autoPlay = true,
    bool fromRoom = false,
    Duration? position,
  }) async {
    loads++;
    queue.add(tracks);
    mediaItem.add(tracks[index]);
    currentPosition = position ?? Duration.zero;
    playbackState.add(
      PlaybackState(
        playing: autoPlay,
        processingState: AudioProcessingState.ready,
      ),
    );
    roomControl?.call('GOTO');
  }

  @override
  Future<void> pause() async {
    playbackState.add(playbackState.value.copyWith(playing: false));
    roomControl?.call('PAUSE');
  }

  @override
  Future<void> seek(Duration position) async {
    seeks++;
    currentPosition = position;
    roomControl?.call('seek');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Notifier extends ListenTogetherNotifier {
  @override
  final _Api roomApi = _Api();
  @override
  final _Player roomPlayer = _Player();
}

void main() {
  late ProviderContainer container;
  late _Notifier service;
  setUp(() {
    container = ProviderContainer(
      overrides: [listenTogetherProvider.overrideWith(_Notifier.new)],
    );
    service = container.read(listenTogetherProvider.notifier) as _Notifier;
  });
  tearDown(() => container.dispose());
  testWidgets('rejected chat and leave keep the room usable for retry', (
    tester,
  ) async {
    await service.acceptNeteaseMultiInvite(roomId: 'room', inviterUid: '4');
    await tester.pump();
    ListenTogetherState current() => container.read(listenTogetherProvider);
    service.roomApi.reject = true;
    await service.sendMultiChatMessage('test');
    expect(current().messages, isEmpty);
    await service.leaveRoom();
    expect(current().inRoom, isTrue);
    expect(service.roomPlayer.roomNext, isNotNull);
    service.roomApi.reject = false;
    service.roomApi.offline = true;
    await service.leaveRoom();
    expect(current().inRoom, isTrue);
    service.roomApi.offline = false;
    await service.sendMultiChatMessage('test');
    expect(current().messages, hasLength(1));
    await service.leaveRoom();
    expect(current().inRoom, isFalse);
  });
  testWidgets(
    'multi avoids duplicate requests and votes through stale refreshes',
    (tester) async {
      await service.acceptNeteaseMultiInvite(roomId: 'room', inviterUid: '4');
      await tester.pump();
      final add = service.roomPlayer.roomRequest!;
      final api = service.roomApi;
      await add(api.song);
      await add('20');
      expect(api.adds, 0);
      await Future.wait([add('21'), add('21')]);
      await add('21');
      expect(api.adds, 1);
      final track = container.read(listenTogetherProvider).waiting.single;
      await Future.wait([service.upSong(track), service.upSong(track)]);
      await service.upSong(track);
      expect(api.votes, 1);
      final updated = container.read(listenTogetherProvider).waiting.single;
      expect(updated.voted, isTrue);
      expect(updated.votes, 4);
      final notice = container.read(listenTogetherProvider).notice;
      expect(notice, isNotNull);
      expect(notice!.isError, isFalse);
      await service.leaveRoom();
    },
  );
  testWidgets(
    'multi starts fresh track at 0:00 instead of clipping first ~2s',
    (tester) async {
      final h = service.roomPlayer;
      final api = service.roomApi;
      api.elapsed = 2100;
      await service.acceptNeteaseMultiInvite(roomId: 'room', inviterUid: '4');
      await tester.pump();
      expect(h.loads, 1);
      expect(h.currentPosition, Duration.zero);
      await service.leaveRoom();
    },
  );
  for (final repeat in [false, true]) {
    testWidgets(
      'multi waits at EOF until a new queue entry (repeat: $repeat)',
      (tester) async {
        final h = service.roomPlayer;
        final api = service.roomApi;
        await service.acceptNeteaseMultiInvite(roomId: 'room', inviterUid: '4');
        await tester.pump();
        expect(h.loads, 1);
        api.elapsed = 0;
        await tester.pump(const Duration(seconds: 2));
        expect(h.seeks, 0);
        h.roomControl!('ENDED');
        h.playbackState.add(
          PlaybackState(processingState: AudioProcessingState.completed),
        );
        for (final elapsed in [91000, 0, 2000]) {
          api.elapsed = elapsed;
          await tester.pump(const Duration(seconds: 2));
        }
        expect(api.polls, 5);
        expect(h.resumes, 0);
        expect(h.seeks, 0);
        expect(h.loads, 1);
        api.biz++;
        if (!repeat) api.song = '12';
        api.elapsed = 300;
        await tester.pump(const Duration(seconds: 2));
        expect(h.loads, 2);
        expect(h.mediaItem.value?.id, api.song);
        expect(h.currentPosition.inMilliseconds, closeTo(300, 150));
        expect(h.playbackState.value.playing, isTrue);
        await service.leaveRoom();
      },
    );
  }

  Future<void> join() =>
      service.acceptNeteaseDuoInvite(roomId: 'room', inviterId: '4');
  testWidgets(
    'restore official room without reading inbox or sending invitations',
    (tester) async {
      await service.refreshInboxInvites(restoreOnly: true);
      await tester.pump();
      expect(container.read(listenTogetherProvider).roomId, 'room');
      expect(service.roomApi.commands, isEmpty);
      await service.leaveRoom();
    },
  );
  testWidgets('duo catches startup lag without a new command or echo', (
    tester,
  ) async {
    final h = service.roomPlayer;
    await join();
    await tester.pump();
    h.currentPosition = const Duration(seconds: 8);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(h.currentPosition.inMilliseconds, greaterThanOrEqualTo(12000));
    expect(h.seeks, 1);
    expect(service.roomApi.commands, isEmpty);
    expect(h.loads, 1);
    await service.leaveRoom();
  });
  testWidgets(
    'a successful HTTP response in the wrong room does not start playback',
    (tester) async {
      service.roomApi.wrongRoom = true;
      await join();
      await tester.pump();
      expect(container.read(listenTogetherProvider).inRoom, false);
      expect(service.roomApi.polls, 0);
    },
  );
  testWidgets(
    'server commands do not echo, network retry follows latest and exit cancels pending work',
    (tester) async {
      final api = service.roomApi;
      final h = service.roomPlayer;
      await join();
      await tester.pump();
      expect(h.mediaItem.value?.id, '9');
      expect(h.playbackState.value.playing, true);
      api.offline = true;
      await tester.pump(const Duration(milliseconds: 1500));
      expect(container.read(listenTogetherProvider).statusText, contains('重试'));
      api.offline = false;
      api.seq++;
      api.song = '10';
      api.playing = false;
      await tester.pump(const Duration(seconds: 2));
      expect(h.mediaItem.value?.id, '10');
      expect(h.playbackState.value.playing, false);
      expect(api.writes, 0);
      expect(api.commands, isEmpty);
      api.latency = Completer();
      await tester.pump(const Duration(milliseconds: 1500));
      final count = api.polls;
      await tester.pump(const Duration(seconds: 10));
      expect(api.polls, count);
      await service.leaveRoom();
      api.latency!.complete({
        'code': 200,
        'data': {
          'playCommand': {'targetSongId': '11', 'serverSeq': 9},
        },
      });
      await tester.pump(const Duration(seconds: 5));
      expect(api.polls, count);
      expect(h.mediaItem.value?.id, '10');
      expect(h.roomControl, isNull);
      expect(container.read(listenTogetherProvider).inRoom, false);
    },
  );
  testWidgets('host sends exactly one fresh playhead when a guest arrives', (
    tester,
  ) async {
    final api = service.roomApi..owner = 3;
    final h = service.roomPlayer;
    await h.updateQueue(
      await api.songDetailsByIds(['9', '10']),
      position: const Duration(seconds: 12),
    );
    await service.createNeteaseDuoRoom();
    await tester.pump();
    expect(container.read(listenTogetherProvider).statusText, contains('等待好友'));
    api.hasGuest = true;
    h.currentPosition = const Duration(seconds: 95);
    for (int i = 0; i < 7; i++) {
      await tester.pump(const Duration(milliseconds: 1500));
    }
    expect(api.commands, [('GOTO', 12000), ('seek', 95000)]);
    expect(container.read(listenTogetherProvider).members.length, 2);
    await service.leaveRoom();
  });

  testWidgets('multi push song still confirms when follow-up queue refresh fails', (
    tester,
  ) async {
    await service.acceptNeteaseMultiInvite(roomId: 'room', inviterUid: '4');
    await tester.pump();
    service.roomApi.failQueueRefresh = true;
    await service.roomPlayer.roomRequest!('29');
    expect(service.roomApi.adds, 1);
    final notice = container.read(listenTogetherProvider).notice;
    expect(notice, isNotNull);
    expect(notice!.isError, isFalse);
    await service.leaveRoom();
  });

  testWidgets('sync never seeks past track duration when server position overshoots', (
    tester,
  ) async {
    final h = service.roomPlayer;
    final api = service.roomApi;
    api.elapsed = 15000;
    await service.acceptNeteaseMultiInvite(roomId: 'room', inviterUid: '4');
    await tester.pump();
    expect(h.seeks, 0);
    // Server reports position beyond currentDuration (92s)
    api.elapsed = 120000;
    await tester.pump(const Duration(seconds: 2));
    expect(h.seeks, 0);
    await service.leaveRoom();
  });

  testWidgets('account change mid-flight clears busy flag instead of deadlocking', (
    tester,
  ) async {
    final gate = Completer<Map<String, dynamic>>();
    service.roomApi.createGate = gate;
    final pending = service.createNeteaseDuoRoom();
    expect(container.read(listenTogetherProvider).busy, isTrue);
    service.roomApi.hasCookie = false;
    gate.complete({
      'code': 200,
      'data': {'roomId': 'room'},
    });
    await pending;
    expect(container.read(listenTogetherProvider).busy, isFalse);
    expect(container.read(listenTogetherProvider).inRoom, isFalse);
  });

  testWidgets('multi queue paginates past 30 songs and stops on duplicate cursor', (
    tester,
  ) async {
    final api = service.roomApi;
    api.queuePages = {
      '': {
        'code': 200,
        'data': {
          'songLists': [
            {
              'playing': true,
              'rcmdUid': 4,
              'nickname': '夏_空',
              'songInfo': {'resourceId': 9, 'bizId': 100, 'title': 'Now'},
            },
            for (var i = 1; i <= 29; i++)
              {
                'rcmdUid': i.isEven ? 3 : 4,
                'nickname': i.isEven ? 'A' : '夏_空',
                'songInfo': {
                  'resourceId': 1000 + i,
                  'bizId': 200 + i,
                  'title': 'Song $i',
                },
              },
          ],
          'page': {'more': true, 'cursor': 'p2'},
        },
      },
      'p2': {
        'code': 200,
        'data': {
          'songLists': [
            for (var i = 30; i <= 45; i++)
              {
                'rcmdUid': 3,
                'nickname': 'A',
                'songInfo': {
                  'resourceId': 1000 + i,
                  'bizId': 200 + i,
                  'title': 'Song $i',
                },
              },
          ],
          // Repeating the same cursor must terminate safely without infinite loop.
          'page': {'more': true, 'cursor': 'p2'},
        },
      },
    };

    await service.acceptNeteaseMultiInvite(roomId: 'room', inviterUid: '4');
    await tester.pump();

    final st = container.read(listenTogetherProvider);
    expect(st.waiting.length, 45);
    expect(st.currentSongRcmdUid, '4');
    expect(st.currentSongRcmdName, '夏_空');
    expect(
      st.resolveRecommenderLabel(
        rcmdUid: st.currentSongRcmdUid,
        rcmdNickname: st.currentSongRcmdName,
        selfUserId: service.selfUserId,
      ),
      '夏_空',
    );
    await service.leaveRoom();
  });

  testWidgets('multi removes own pushed song, blocks others, and handles rejection', (
    tester,
  ) async {
    final api = service.roomApi;
    api.queuePages = {
      '': {
        'code': 200,
        'data': {
          'songLists': [
            {
              'playing': true,
              'rcmdUid': 0,
              'songInfo': {'resourceId': 9, 'bizId': 100, 'title': 'Now'},
            },
            {
              'rcmdUid': 3,
              'nickname': 'A',
              'songInfo': {'resourceId': 20, 'bizId': 110, 'title': 'Mine'},
            },
            {
              'rcmdUid': 4,
              'nickname': '夏_空',
              'songInfo': {'resourceId': 21, 'bizId': 111, 'title': 'Other'},
            },
          ],
          'page': {'more': false, 'cursor': ''},
        },
      },
    };
    api.playSongRcmdUid = 0;

    await service.acceptNeteaseMultiInvite(roomId: 'room', inviterUid: '4');
    await tester.pump();

    var st = container.read(listenTogetherProvider);
    expect(st.waiting.length, 2);
    expect(
      st.resolveRecommenderLabel(
        rcmdUid: st.currentSongRcmdUid,
        rcmdNickname: st.currentSongRcmdName,
        selfUserId: service.selfUserId,
      ),
      '系统推荐',
    );

    final mine = st.waiting.first;
    final other = st.waiting.last;
    expect(service.canRemoveSong(mine), isTrue);
    expect(service.canRemoveSong(other), isFalse);

    // Deleting another member's song is blocked locally without hitting the API.
    expect(await service.removeSong(other), isFalse);
    expect(api.removes, 0);
    expect(container.read(listenTogetherProvider).notice?.isError, isTrue);

    // Server rejection must not forge local deletion.
    api.removeFailedCode = 5001;
    api.removeFailedMsg = '该歌曲暂不可删除';
    expect(await service.removeSong(mine), isFalse);
    expect(api.removes, 1);
    expect(container.read(listenTogetherProvider).waiting.length, 2);
    expect(
      container.read(listenTogetherProvider).notice?.message,
      '该歌曲暂不可删除',
    );

    // Confirmed delete removes the item from state and lets the user re-push it.
    api.removeFailedCode = null;
    api.removeFailedMsg = null;
    api.queuePages = null;
    expect(await service.removeSong(mine), isTrue);
    expect(api.removes, 2);
    st = container.read(listenTogetherProvider);
    expect(st.waiting, isEmpty);
    expect(st.notice?.isError, isFalse);

    // Re-pushing the deleted track is not blocked by stale client debounce.
    await service.roomPlayer.roomRequest!('20');
    expect(api.adds, 1);
    await service.leaveRoom();
  });

  testWidgets('multi push surfaces server failedCode/failedMsg instead of faking success', (
    tester,
  ) async {
    final api = service.roomApi;
    await service.acceptNeteaseMultiInvite(roomId: 'room', inviterUid: '4');
    await tester.pump();

    api.addFailedCode = 20010;
    api.addFailedMsg = '房间待播歌曲已达上限';
    await service.roomPlayer.roomRequest!('31');

    final notice = container.read(listenTogetherProvider).notice;
    expect(notice, isNotNull);
    expect(notice!.isError, isTrue);
    expect(notice.message, '房间待播歌曲已达上限');
    await service.leaveRoom();
  });
}
