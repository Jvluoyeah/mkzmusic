import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum TogetherMode {
  none,
  neteaseDuo, // Official NetEase 2-person Listen Together
  neteaseMulti, // Official NetEase Multi-person Listen Together (/api/listen/together/multi/*)
}

class TogetherMember {
  final String id;
  final String name;
  final String avatar;
  final bool isHost;

  const TogetherMember({
    required this.id,
    required this.name,
    this.avatar = '',
    this.isHost = false,
  });
}

class TogetherChatMessage {
  final String sender;
  final String text;
  final DateTime time;

  const TogetherChatMessage({
    required this.sender,
    required this.text,
    required this.time,
  });
}

class ListenTogetherState {
  final TogetherMode mode;
  final String roomId;
  final String chatRoomId;
  final String roomName;
  final String inviteLink;
  final List<TogetherMember> members;
  final List<TogetherChatMessage> messages;
  final List<IncomingListenInvite> inboxInvites;
  final String statusText;
  final bool busy;

  const ListenTogetherState({
    this.mode = TogetherMode.none,
    this.roomId = '',
    this.chatRoomId = '',
    this.roomName = '',
    this.inviteLink = '',
    this.members = const [],
    this.messages = const [],
    this.inboxInvites = const [],
    this.statusText = '未加入一起听房间',
    this.busy = false,
  });

  bool get inRoom => mode != TogetherMode.none;

  ListenTogetherState copyWith({
    TogetherMode? mode,
    String? roomId,
    String? chatRoomId,
    String? roomName,
    String? inviteLink,
    List<TogetherMember>? members,
    List<TogetherChatMessage>? messages,
    List<IncomingListenInvite>? inboxInvites,
    String? statusText,
    bool? busy,
  }) {
    return ListenTogetherState(
      mode: mode ?? this.mode,
      roomId: roomId ?? this.roomId,
      chatRoomId: chatRoomId ?? this.chatRoomId,
      roomName: roomName ?? this.roomName,
      inviteLink: inviteLink ?? this.inviteLink,
      members: members ?? this.members,
      messages: messages ?? this.messages,
      inboxInvites: inboxInvites ?? this.inboxInvites,
      statusText: statusText ?? this.statusText,
      busy: busy ?? this.busy,
    );
  }
}

class ListenTogetherNotifier extends Notifier<ListenTogetherState> {
  Timer? _syncTimer;
  int _clientSeq = 1;
  int _playlistVersion = 1;
  String _lastSyncedSongId = '';
  bool _suppressRemoteBroadcast = false;
  StreamSubscription<MediaItem?>? _mediaSub;
  StreamSubscription<PlaybackState>? _stateSub;

  @override
  ListenTogetherState build() {
    ref.onDispose(() {
      _stopLoops();
    });
    return const ListenTogetherState();
  }

  TogetherMember _selfMember({required bool isHost}) {
    final user = NeteaseApiService().currentUser;
    return TogetherMember(
      id: (user?.userId ?? Random().nextInt(999999)).toString(),
      name: user?.nickname ?? 'Mikazsuki 听众',
      avatar: user?.avatarUrl ?? '',
      isHost: isHost,
    );
  }

  ({String roomId, String chatRoomId, bool success}) _extractMultiRoomInfo(
    Map<String, dynamic> res,
  ) {
    final data = res['data'] as Map? ?? {};
    final snapshot = data['multiLtRoomSnapshot'] as Map? ?? {};
    final dto = (snapshot['multiRoomInfoDTO'] as Map?) ??
        (snapshot['roomInfo'] as Map?) ??
        (data['roomInfo'] as Map?) ??
        {};
    final roomId = (snapshot['roomId'] ??
            dto['roomId'] ??
            data['roomId'] ??
            '')
        .toString()
        .trim();
    final chatRoomId = (dto['chatRoomId'] ??
            snapshot['chatRoomId'] ??
            data['chatRoomId'] ??
            '')
        .toString()
        .trim();
    final success = data['success'] == true || roomId.isNotEmpty;
    return (roomId: roomId, chatRoomId: chatRoomId, success: success);
  }

  String _extractErrorReason(Map<String, dynamic> res, String fallback) {
    final data = res['data'] as Map? ?? {};
    final candidates = [
      data['failedMsg'],
      data['message'],
      data['msg'],
      res['message'],
      res['msg'],
    ];
    for (final c in candidates) {
      final s = c?.toString().trim() ?? '';
      if (s.isNotEmpty) return s;
    }
    return fallback;
  }

  String _validCurrentSongId() {
    final id = MikazsukiMusicHandler().mediaItem.value?.id.trim() ?? '';
    if (RegExp(r'^[1-9]\d{0,23}$').hasMatch(id)) {
      return id;
    }
    return '186016';
  }

  Future<void> refreshInboxInvites() async {
    state = state.copyWith(busy: true);
    try {
      final api = NeteaseApiService();
      final invites = await api.fetchIncomingListenInvites();

      // Check existing official multi-person room first, then official duo room
      if (!state.inRoom && api.hasCookie) {
        final multiSt = await api.multiListenStatus();
        final multiInfo = _extractMultiRoomInfo(multiSt);
        if (multiInfo.roomId.isNotEmpty) {
          final uid = api.currentUser?.userId ?? 0;
          state = state.copyWith(
            mode: TogetherMode.neteaseMulti,
            roomId: multiInfo.roomId,
            chatRoomId: multiInfo.chatRoomId,
            roomName: '多人一起听',
            inviteLink:
                'https://st.music.163.com/listen-together/multi/share/?roomId=${multiInfo.roomId}&inviterUid=$uid',
            members: [_selfMember(isHost: true)],
            inboxInvites: invites,
            statusText: '已恢复多人一起听房间',
            busy: false,
          );
          _startMultiSyncLoop();
          return;
        }

        final duoSt = await api.listenTogetherStatus();
        final duoData = duoSt['data'] as Map?;
        if (duoData != null && duoData['inRoom'] == true) {
          final roomInfo = duoData['roomInfo'] as Map? ?? {};
          final rid = (roomInfo['roomId'] ?? '').toString();
          if (rid.isNotEmpty) {
            final users = _parseRoomUsers(roomInfo);
            final uid = api.currentUser?.userId ?? 0;
            state = state.copyWith(
              mode: TogetherMode.neteaseDuo,
              roomId: rid,
              roomName: '网易云官方双人一起听',
              inviteLink:
                  'https://st.music.163.com/listen-together/share/?roomId=$rid&inviterId=$uid',
              members: users.isNotEmpty ? users : [_selfMember(isHost: true)],
              inboxInvites: invites,
              statusText: '已恢复网易云官方双人一起听房间',
              busy: false,
            );
            _startDuoSyncLoop();
            return;
          }
        }
      }

      state = state.copyWith(
        inboxInvites: invites,
        statusText: invites.isEmpty
            ? '暂未在私信中发现新的一起听邀请（也可直接粘贴官方邀请链接加入）'
            : '发现 ${invites.length} 条来自好友的一起听邀请',
        busy: false,
      );
    } catch (e) {
      state = state.copyWith(statusText: '检查邀请失败: $e', busy: false);
    }
  }

  List<TogetherMember> _parseRoomUsers(Map roomInfo) {
    final creatorId = roomInfo['creatorId'];
    return (roomInfo['roomUsers'] as List? ?? [])
        .whereType<Map>()
        .map(
          (u) => TogetherMember(
            id: (u['userId'] ?? '').toString(),
            name: (u['nickname'] ?? '好友').toString(),
            avatar: (u['avatarUrl'] ?? '').toString(),
            isHost: u['userId'] == creatorId,
          ),
        )
        .toList();
  }

  // ==================== 1. Official NetEase Duo Room ====================

  Future<void> createNeteaseDuoRoom() async {
    final api = NeteaseApiService();
    if (!api.hasCookie) {
      state = state.copyWith(statusText: '请先登录网易云账号再创建双人一起听');
      return;
    }
    await leaveRoom();
    state = state.copyWith(busy: true, statusText: '正在创建网易云官方双人一起听...');
    try {
      final res = await api.listenTogetherCreateRoom();
      final code = (res['code'] as num?)?.toInt() ?? 0;
      final data = res['data'] as Map? ?? {};
      final roomInfo = data['roomInfo'] as Map? ?? {};
      final roomId = (roomInfo['roomId'] ?? data['roomId'] ?? '').toString();
      if (code != 200 || roomId.isEmpty) {
        state = state.copyWith(
          busy: false,
          statusText: '创建失败（${_extractErrorReason(res, '请稍后重试')}）',
        );
        return;
      }
      final uid = api.currentUser?.userId ?? 0;
      final shareUrl =
          'https://st.music.163.com/listen-together/share/?roomId=$roomId&inviterId=$uid';
      state = state.copyWith(
        mode: TogetherMode.neteaseDuo,
        roomId: roomId,
        roomName: '网易云官方双人一起听',
        inviteLink: shareUrl,
        members: [_selfMember(isHost: true)],
        statusText: '已创建官方双人房间，复制邀请链接发送给好友即可加入',
        busy: false,
      );
      _startDuoSyncLoop();
    } catch (e) {
      state = state.copyWith(busy: false, statusText: '创建失败: $e');
    }
  }

  Future<void> acceptNeteaseDuoInvite({
    required String roomId,
    required String inviterId,
  }) async {
    final api = NeteaseApiService();
    if (!api.hasCookie) {
      state = state.copyWith(statusText: '请先登录网易云账号再接受邀请');
      return;
    }
    await leaveRoom();
    state = state.copyWith(busy: true, statusText: '正在加入官方双人一起听...');
    try {
      final res = await api.listenTogetherAccept(
        roomId: roomId.trim(),
        inviterId: inviterId.trim(),
      );
      final code = (res['code'] as num?)?.toInt() ?? 0;
      if (code != 200) {
        state = state.copyWith(
          busy: false,
          statusText: '加入失败（${_extractErrorReason(res, '房间可能已关闭')}）',
        );
        return;
      }
      state = state.copyWith(
        mode: TogetherMode.neteaseDuo,
        roomId: roomId.trim(),
        roomName: '网易云官方双人一起听',
        inviteLink:
            'https://st.music.163.com/listen-together/share/?roomId=${roomId.trim()}&inviterId=${inviterId.trim()}',
        members: [_selfMember(isHost: false)],
        statusText: '已加入网易云官方双人一起听，正在同步歌单...',
        busy: false,
      );
      _startDuoSyncLoop();
      await _pullNeteaseDuoPlaylist(roomId.trim());
    } catch (e) {
      state = state.copyWith(busy: false, statusText: '加入失败: $e');
    }
  }

  Future<void> _pullNeteaseDuoPlaylist(String roomId) async {
    try {
      final plRes = await NeteaseApiService().listenTogetherGetPlaylist(roomId);
      final data = plRes['data'] as Map? ?? {};
      final playlist = data['playlist'] as Map? ?? {};
      final rawIds = (playlist['displayList'] as List? ?? [])
          .map((e) => e.toString())
          .toList();
      if (rawIds.isNotEmpty) {
        final tracks = await NeteaseApiService().songDetailsByIds(rawIds);
        if (tracks.isNotEmpty) {
          _suppressRemoteBroadcast = true;
          await MikazsukiMusicHandler().updateQueue(
            tracks,
            index: 0,
            queueName: 'together-$roomId',
          );
          _suppressRemoteBroadcast = false;
        }
      }
    } catch (e) {
      debugPrint('_pullNeteaseDuoPlaylist error: $e');
    }
  }

  // ==================== 2. Official NetEase Multi-Person Room ====================

  Future<void> createNeteaseMultiRoom({bool allowStrangerMatch = false}) async {
    final api = NeteaseApiService();
    if (!api.hasCookie) {
      state = state.copyWith(statusText: '请先登录网易云账号再创建多人一起听');
      return;
    }
    await leaveRoom();
    state = state.copyWith(busy: true, statusText: '正在创建多人一起听房间...');
    try {
      final currentSongId = _validCurrentSongId();
      final res = await api.multiListenCreate(
        songId: currentSongId,
        allowStrangerMatch: allowStrangerMatch,
      );
      final code = (res['code'] as num?)?.toInt() ?? 0;
      var info = _extractMultiRoomInfo(res);
      if (code == 200 && info.roomId.isEmpty && info.success) {
        final statusRes = await api.multiListenStatus();
        info = _extractMultiRoomInfo(statusRes);
      }

      if (code != 200 || info.roomId.isEmpty) {
        state = state.copyWith(
          busy: false,
          statusText: '创建多人房间失败（${_extractErrorReason(res, '请先播放一首歌曲后重试')}）',
        );
        return;
      }

      final uid = api.currentUser?.userId ?? 0;
      final shareUrl =
          'https://st.music.163.com/listen-together/multi/share/?roomId=${info.roomId}&inviterUid=$uid';
      state = state.copyWith(
        mode: TogetherMode.neteaseMulti,
        roomId: info.roomId,
        chatRoomId: info.chatRoomId,
        roomName: allowStrangerMatch ? '多人一起听（公开匹配）' : '多人一起听（好友房间）',
        inviteLink: shareUrl,
        members: [_selfMember(isHost: true)],
        statusText: '已创建多人一起听房间，复制邀请链接发给好友即可加入',
        busy: false,
      );
      _startMultiSyncLoop();
    } catch (e) {
      state = state.copyWith(busy: false, statusText: '创建多人房间失败，请检查网络连接');
    }
  }

  Future<void> matchNeteaseMultiRoom() async {
    final api = NeteaseApiService();
    if (!api.hasCookie) {
      state = state.copyWith(statusText: '请先登录网易云账号以匹配多人一起听');
      return;
    }
    await leaveRoom();
    state = state.copyWith(busy: true, statusText: '正在匹配多人一起听房间...');
    try {
      final currentSongId = _validCurrentSongId();
      final res = await api.multiListenMatch(songId: currentSongId);
      final code = (res['code'] as num?)?.toInt() ?? 0;
      var info = _extractMultiRoomInfo(res);
      if (code == 200 && info.roomId.isEmpty) {
        await Future.delayed(const Duration(milliseconds: 600));
        final statusRes = await api.multiListenStatus();
        info = _extractMultiRoomInfo(statusRes);
      }
      if (code != 200 || info.roomId.isEmpty) {
        state = state.copyWith(
          busy: false,
          statusText:
              '匹配请求已发送（${_extractErrorReason(res, '正在寻找房间')}），稍后可点击刷新邀请查看房间状态',
        );
        return;
      }
      final uid = api.currentUser?.userId ?? 0;
      state = state.copyWith(
        mode: TogetherMode.neteaseMulti,
        roomId: info.roomId,
        chatRoomId: info.chatRoomId,
        roomName: '多人匹配房间',
        inviteLink:
            'https://st.music.163.com/listen-together/multi/share/?roomId=${info.roomId}&inviterUid=$uid',
        members: [_selfMember(isHost: false)],
        statusText: '已匹配进入多人一起听房间',
        busy: false,
      );
      _startMultiSyncLoop();
    } catch (e) {
      state = state.copyWith(busy: false, statusText: '匹配失败，请检查网络连接');
    }
  }

  Future<void> acceptNeteaseMultiInvite({
    required String roomId,
    required String inviterUid,
  }) async {
    final api = NeteaseApiService();
    if (!api.hasCookie) {
      state = state.copyWith(statusText: '请先登录网易云账号再加入多人一起听');
      return;
    }
    await leaveRoom();
    state = state.copyWith(busy: true, statusText: '正在加入多人一起听...');
    try {
      final res = await api.multiListenJoin(
        roomId: roomId.trim(),
        inviterUid: inviterUid.trim(),
      );
      final code = (res['code'] as num?)?.toInt() ?? 0;
      if (code != 200) {
        state = state.copyWith(
          busy: false,
          statusText: '加入多人房间失败（${_extractErrorReason(res, '房间可能已关闭')}）',
        );
        return;
      }
      var info = _extractMultiRoomInfo(res);
      if (info.chatRoomId.isEmpty) {
        final statusRes = await api.multiListenStatus();
        final stInfo = _extractMultiRoomInfo(statusRes);
        if (stInfo.chatRoomId.isNotEmpty) {
          info = (
            roomId: info.roomId.isNotEmpty ? info.roomId : stInfo.roomId,
            chatRoomId: stInfo.chatRoomId,
            success: true,
          );
        }
      }
      final targetRoomId = info.roomId.isNotEmpty ? info.roomId : roomId.trim();
      state = state.copyWith(
        mode: TogetherMode.neteaseMulti,
        roomId: targetRoomId,
        chatRoomId: info.chatRoomId,
        roomName: '多人一起听',
        inviteLink:
            'https://st.music.163.com/listen-together/multi/share/?roomId=$targetRoomId&inviterUid=${inviterUid.trim()}',
        members: [_selfMember(isHost: false)],
        statusText: '已加入多人一起听房间',
        busy: false,
      );
      _startMultiSyncLoop();
    } catch (e) {
      state = state.copyWith(busy: false, statusText: '加入多人房间失败，请检查网络连接');
    }
  }

  /// Smart parser for both NetEase official Duo and Multi-person invite links.
  Future<void> joinFromAnyInvite(String rawInput) async {
    final text = rawInput.trim();
    if (text.isEmpty) {
      state = state.copyWith(statusText: '请先粘贴网易云一起听邀请链接');
      return;
    }

    final roomMatch = RegExp(r'roomId=([A-Za-z0-9_\-]+)').firstMatch(text);
    final inviterUidMatch = RegExp(r'inviterUid=(\d+)').firstMatch(text);
    final inviterIdMatch = RegExp(r'inviterId=(\d+)').firstMatch(text);
    final roomId = roomMatch?.group(1) ?? '';
    final inviter = inviterUidMatch?.group(1) ?? inviterIdMatch?.group(1) ?? '';

    if (roomId.isEmpty || inviter.isEmpty) {
      state = state.copyWith(
        statusText: '未识别到有效的一起听邀请链接，请粘贴完整的分享链接或在下方手动填写',
      );
      return;
    }

    if (text.contains('/multi/') || inviterUidMatch != null) {
      await acceptNeteaseMultiInvite(roomId: roomId, inviterUid: inviter);
    } else {
      // Try duo first; if NetEase reports wrong room type, fallback to multi
      await acceptNeteaseDuoInvite(roomId: roomId, inviterId: inviter);
      if (!state.inRoom) {
        await acceptNeteaseMultiInvite(roomId: roomId, inviterUid: inviter);
      }
    }
  }

  Future<void> sendMultiChatMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || state.mode != TogetherMode.neteaseMulti) return;
    final selfName = _selfMember(isHost: false).name;
    state = state.copyWith(
      messages: [
        ...state.messages,
        TogetherChatMessage(sender: selfName, text: trimmed, time: DateTime.now()),
      ],
    );
    if (state.chatRoomId.isNotEmpty) {
      try {
        await NeteaseApiService().multiListenChatSend(
          chatRoomId: state.chatRoomId,
          roomId: state.roomId,
          text: trimmed,
        );
      } catch (_) {}
    }
  }

  // ==================== Sync Loops ====================

  void _startDuoSyncLoop() {
    _stopLoops();
    _attachPlaybackBroadcast();
    _syncTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
      if (state.mode != TogetherMode.neteaseDuo || state.roomId.isEmpty) return;
      final handler = MikazsukiMusicHandler();
      final media = handler.mediaItem.value;
      if (media?.id.startsWith('file:') == true) return;
      final isPlaying = handler.playbackState.value.playing;
      try {
        await NeteaseApiService().listenTogetherHeartbeat(
          roomId: state.roomId,
          songId: media?.id ?? '0',
          playStatus: isPlaying ? 'PLAY' : 'PAUSE',
          progressMs: handler.currentPosition.inMilliseconds,
        );
        final status = await NeteaseApiService().listenTogetherStatus();
        final data = status['data'] as Map?;
        if (data != null && data['inRoom'] == true) {
          final users = _parseRoomUsers(data['roomInfo'] as Map? ?? {});
          if (users.isNotEmpty) {
            state = state.copyWith(
              members: users,
              statusText: '网易云官方双人一起听进行中 · ${users.length} 人在线',
            );
          }
        }
      } catch (_) {}
    });
  }

  void _startMultiSyncLoop() {
    _stopLoops();
    _attachPlaybackBroadcast();
    _pollMultiRoomOnce();
    _syncTimer = Timer.periodic(const Duration(seconds: 4), (_) => _pollMultiRoomOnce());
  }

  Future<void> _pollMultiRoomOnce() async {
    if (state.mode != TogetherMode.neteaseMulti || state.roomId.isEmpty) return;
    final api = NeteaseApiService();
    try {
      await api.multiListenHeartbeat(state.roomId);
      final userRes = await api.multiListenUserList(state.roomId);
      final userData = userRes['data'] as Map? ?? {};
      final rawUsers = (userData['roomUsers'] ?? userData['users'] ?? []) as List;
      final members = rawUsers.whereType<Map>().map((u) {
        final profile = (u['userProfile'] as Map?) ?? u;
        return TogetherMember(
          id: (profile['userId'] ?? u['userId'] ?? '').toString(),
          name: (profile['nickname'] ?? u['nickname'] ?? '听友').toString(),
          avatar: (profile['avatarUrl'] ?? u['avatarUrl'] ?? '').toString(),
          isHost: u['role'] == 1 || u['isCreator'] == true,
        );
      }).toList();

      final chatRes = await api.multiListenChatHistory(state.roomId);
      final chatList = ((chatRes['data'] as Map?)?['msgs'] as List? ?? [])
          .whereType<Map>()
          .map((m) => TogetherChatMessage(
                sender: ((m['fromUser'] as Map?)?['nickname'] ?? '房间成员').toString(),
                text: (m['msg'] ?? m['content'] ?? '').toString(),
                time: DateTime.fromMillisecondsSinceEpoch(
                  (m['time'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
                ),
              ))
          .where((m) => m.text.isNotEmpty)
          .toList();

      state = state.copyWith(
        members: members.isNotEmpty ? members : state.members,
        messages: chatList.isNotEmpty ? chatList : state.messages,
        statusText:
            '网易云官方多人一起听进行中 · ${members.isNotEmpty ? members.length : state.members.length} 人在线',
      );
    } catch (e) {
      debugPrint('_pollMultiRoomOnce error: $e');
    }
  }

  void _attachPlaybackBroadcast() {
    _mediaSub?.cancel();
    _stateSub?.cancel();
    final handler = MikazsukiMusicHandler();

    _mediaSub = handler.mediaItem.listen((item) async {
      if (_suppressRemoteBroadcast ||
          item == null ||
          item.id.startsWith('file:') ||
          !state.inRoom)
        return;
      if (state.mode == TogetherMode.neteaseDuo) {
        final former = _lastSyncedSongId.isEmpty ? item.id : _lastSyncedSongId;
        _lastSyncedSongId = item.id;
        _clientSeq++;
        final uid = NeteaseApiService().currentUser?.userId ?? 0;
        final queueIds = handler.queue.value
            .where((e) => !e.id.startsWith('file:'))
            .map((e) => e.id)
            .toList();
        if (queueIds.isNotEmpty && uid > 0) {
          _playlistVersion++;
          await NeteaseApiService().listenTogetherSyncPlaylist(
            roomId: state.roomId,
            userId: uid,
            version: _playlistVersion,
            songIds: queueIds,
          );
        }
        await NeteaseApiService().listenTogetherPlayCommand(
          roomId: state.roomId,
          commandType: 'GOTO',
          progressMs: 0,
          playStatus: 'PLAY',
          formerSongId: former,
          targetSongId: item.id,
          clientSeq: _clientSeq,
        );
      } else if (state.mode == TogetherMode.neteaseMulti) {
        await NeteaseApiService().multiListenAddSong(
          roomId: state.roomId,
          songId: item.id,
        );
      }
    });

    _stateSub = handler.playbackState.listen((pb) async {
      if (_suppressRemoteBroadcast ||
          state.mode != TogetherMode.neteaseDuo ||
          handler.mediaItem.value == null) {
        return;
      }
      final songId = handler.mediaItem.value!.id;
      if (songId.startsWith('file:')) return;
      _clientSeq++;
      await NeteaseApiService().listenTogetherPlayCommand(
        roomId: state.roomId,
        commandType: pb.playing ? 'PLAY' : 'PAUSE',
        progressMs: handler.currentPosition.inMilliseconds,
        playStatus: pb.playing ? 'PLAY' : 'PAUSE',
        formerSongId: songId,
        targetSongId: songId,
        clientSeq: _clientSeq,
      );
    });
  }

  Future<void> leaveRoom() async {
    final prevMode = state.mode;
    final prevRoomId = state.roomId;
    _stopLoops();
    if (prevRoomId.isNotEmpty) {
      try {
        if (prevMode == TogetherMode.neteaseDuo) {
          await NeteaseApiService().listenTogetherEnd(prevRoomId);
        } else if (prevMode == TogetherMode.neteaseMulti) {
          await NeteaseApiService().multiListenLeave(prevRoomId);
        }
      } catch (_) {}
    }
    state = ListenTogetherState(
      inboxInvites: state.inboxInvites,
      statusText: '已退出一起听房间',
    );
  }

  void _stopLoops() {
    _syncTimer?.cancel();
    _syncTimer = null;
    _mediaSub?.cancel();
    _mediaSub = null;
    _stateSub?.cancel();
    _stateSub = null;
  }
}

final listenTogetherProvider =
    NotifierProvider<ListenTogetherNotifier, ListenTogetherState>(
  ListenTogetherNotifier.new,
);
