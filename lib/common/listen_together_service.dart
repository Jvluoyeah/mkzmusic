import 'together_protocol.dart';
import 'together_invite.dart';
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

class TogetherNotice {
  final int id;
  final String message;
  final bool isError;

  const TogetherNotice(this.id, this.message, {this.isError = false});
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
  final List<RoomTrack> waiting;
  final String currentSongBiz;
  final String currentSongRcmdUid;
  final String currentSongRcmdName;
  final bool busy;
  final bool sending, sendFailed;
  final TogetherNotice? notice;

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
    this.waiting = const [],
    this.currentSongBiz = '',
    this.currentSongRcmdUid = '',
    this.currentSongRcmdName = '',
    this.busy = false,
    this.sending = false,
    this.sendFailed = false,
    this.notice,
  });

  bool get inRoom => mode != TogetherMode.none;

  String resolveRecommenderLabel({
    required String rcmdUid,
    String rcmdNickname = '',
    String? selfUserId,
  }) {
    final uid = cloudId(rcmdUid);
    final selfUid = cloudId(selfUserId);
    final explicit = rcmdNickname.trim();
    if (explicit.isNotEmpty) {
      return uid.isNotEmpty && uid == selfUid ? '$explicit（我）' : explicit;
    }
    if (uid.isNotEmpty) {
      for (final member in members) {
        if (member.id == uid && member.name.trim().isNotEmpty) {
          final name = member.name.trim();
          return uid == selfUid ? '$name（我）' : name;
        }
      }
      return uid == selfUid ? '我' : '听友';
    }
    return '系统推荐';
  }

  String resolveRecommenderAvatar(String rcmdUid) {
    final uid = cloudId(rcmdUid);
    if (uid.isEmpty) return '';
    for (final member in members) {
      if (member.id == uid && member.avatar.isNotEmpty) {
        return member.avatar;
      }
    }
    return '';
  }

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
    List<RoomTrack>? waiting,
    String? currentSongBiz,
    String? currentSongRcmdUid,
    String? currentSongRcmdName,
    bool? busy,
    bool? sending,
    bool? sendFailed,
    TogetherNotice? notice,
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
      waiting: waiting ?? this.waiting,
      currentSongBiz: currentSongBiz ?? this.currentSongBiz,
      currentSongRcmdUid: currentSongRcmdUid ?? this.currentSongRcmdUid,
      currentSongRcmdName: currentSongRcmdName ?? this.currentSongRcmdName,
      busy: busy ?? this.busy,
      sending: sending ?? this.sending,
      sendFailed: sendFailed ?? this.sendFailed,
      notice: notice ?? this.notice,
    );
  }
}

class ListenTogetherNotifier extends Notifier<ListenTogetherState> {
  NeteaseApiService get roomApi => NeteaseApiService();
  MikazsukiMusicHandler get roomPlayer => MikazsukiMusicHandler();
  Timer? _syncTimer;
  int _clientSeq = 1;
  int _playlistVersion = 1;
  String _lastSyncedSongId = '';
  bool _suppressRemoteBroadcast = false;
  StreamSubscription<List<MediaItem>>? _queueSub;
  int _epoch = 0;
  int _localRevision = 0;
  RoomClock _clock = RoomClock();
  RoomPlayback? _appliedMulti;
  bool _multiEnded = false;
  Future<void> _writes = Future.value();
  bool _localPause = false;
  String _lastQueue = '';
  bool _attached = false;
  int _queueGeneration = 0;
  bool _operationPending = false;
  final _requested = <String, DateTime>{};
  final _votes = <String, int>{};
  final Map<String, MediaItem> _preloadedTracks = {};
  final Set<String> _preloadedUrls = {};
  int _noticeSeq = 0;
  bool _duoHost = false;
  int _duoChecks = 0;

  void _emitNotice(String message, {bool isError = false}) {
    state = state.copyWith(
      statusText: message,
      notice: TogetherNotice(++_noticeSeq, message, isError: isError),
    );
  }

  String _knownSongTitle(String songId) {
    for (final t in state.waiting) {
      if (t.id == songId && t.title.isNotEmpty) return t.title;
    }
    final cached = _preloadedTracks[songId];
    if (cached != null && cached.title.isNotEmpty) return cached.title;
    for (final m in roomPlayer.queue.value) {
      if (m.id == songId && m.title.isNotEmpty) return m.title;
    }
    return '';
  }

  String _share(String room, String inviter, {bool multi = false}) =>
      TogetherInvite(
        room,
        inviter,
        multi: multi,
        songId: _validCurrentSongId(),
      ).url.toString();

  @override
  ListenTogetherState build() {
    ref.onDispose(() {
      _stopLoops();
    });
    return const ListenTogetherState();
  }

  TogetherMember _selfMember({required bool isHost}) {
    final user = roomApi.currentUser;
    return TogetherMember(
      id: (user?.userId ?? Random().nextInt(999999)).toString(),
      name: user?.nickname ?? '月律听众',
      avatar: user?.avatarUrl ?? '',
      isHost: isHost,
    );
  }

  ({String roomId, String chatRoomId, bool success}) _extractMultiRoomInfo(
    Map<String, dynamic> res,
  ) {
    final data = res['data'] as Map? ?? {};
    final snapshot = data['multiLtRoomSnapshot'] as Map? ?? {};
    final dto =
        (snapshot['multiRoomInfoDTO'] as Map?) ??
        (snapshot['roomInfo'] as Map?) ??
        (data['roomInfo'] as Map?) ??
        {};
    final roomId = (snapshot['roomId'] ?? dto['roomId'] ?? data['roomId'] ?? '')
        .toString()
        .trim();
    final chatRoomId =
        (dto['chatRoomId'] ??
                snapshot['chatRoomId'] ??
                data['chatRoomId'] ??
                '')
            .toString()
            .trim();
    final success = data['success'] == true || roomId.isNotEmpty;
    return (roomId: roomId, chatRoomId: chatRoomId, success: success);
  }

  String get selfUserId => cloudId(roomApi.currentUser?.userId);

  bool canRemoveSong(RoomTrack track) =>
      state.mode == TogetherMode.neteaseMulti &&
      track.canBeRemovedBy(selfUserId);

  bool _isMultiOpRejected(Map<String, dynamic> res) {
    if (res['code'] != 200) return true;
    final body = res['data'];
    if (body == false) return true;
    if (body is Map) {
      if (body['result'] == false || body['success'] == false) return true;
      final failedCode = body['failedCode'];
      if (failedCode != null && (int.tryParse('$failedCode') ?? 0) != 0) {
        return true;
      }
    }
    return false;
  }

  String _extractErrorReason(Map<String, dynamic> res, String fallback) {
    if (res['code'] == 301 || res['code'] == 302) return '请重新登录';
    if (res['code'] == 488) return '房间已关闭';
    final body = res['data'];
    final candidates = [
      if (body is Map) body['failedMsg'],
      if (body is Map) body['msg'],
      if (body is Map) body['message'],
      res['message'],
      res['msg'],
    ];
    for (final raw in candidates) {
      final text = (raw ?? '').toString().trim();
      if (text.isNotEmpty &&
          text.length <= 60 &&
          !RegExp(
            r'http|exception|error|stack|[{<>}]',
            caseSensitive: false,
          ).hasMatch(text)) {
        return text;
      }
    }
    return fallback;
  }

  String _validCurrentSongId() {
    final id = roomPlayer.mediaItem.value?.id.trim() ?? '';
    if (RegExp(r'^[1-9]\d{0,23}$').hasMatch(id)) {
      return id;
    }
    return '186016';
  }

  Future<void> refreshInboxInvites({bool restoreOnly = false}) async {
    if (state.busy || (restoreOnly && state.inRoom)) return;
    final epoch = _epoch;
    state = state.copyWith(busy: true);
    try {
      final api = roomApi;
      final owner = (api.currentUser ?? await api.fetchUserAccount())?.userId;
      if (epoch != _epoch) return;
      void verifyAccount() {
        if (owner == null ||
            owner <= 0 ||
            !api.hasCookie ||
            api.currentUser?.userId != owner) {
          throw StateError('account changed');
        }
      }

      verifyAccount();
      final invites = restoreOnly
          ? state.inboxInvites
          : await api.fetchIncomingListenInvites();
      if (epoch != _epoch) return;
      verifyAccount();

      // Check existing official multi-person room first, then official duo room
      if (!state.inRoom && api.hasCookie) {
        final multiSt = await api.multiListenStatus();
        if (epoch != _epoch) return;
        verifyAccount();
        final snapshot = multiSt['data'];
        final multiInfo = _extractMultiRoomInfo(snapshot is Map ? multiSt : {});
        if (multiSt['code'] == 200 &&
            snapshot is Map &&
            snapshot['success'] != false &&
            multiInfo.roomId.isNotEmpty) {
          final uid = api.currentUser?.userId ?? 0;
          state = state.copyWith(
            mode: TogetherMode.neteaseMulti,
            roomId: multiInfo.roomId,
            chatRoomId: multiInfo.chatRoomId,
            roomName: '多人一起听',
            inviteLink: _share(multiInfo.roomId, '$uid', multi: true),
            members: [_selfMember(isHost: true)],
            inboxInvites: invites,
            statusText: '已恢复多人一起听房间',
            busy: false,
          );
          _startMultiSyncLoop();
          return;
        }

        final duoSt = await api.listenTogetherStatus();
        if (epoch != _epoch) return;
        verifyAccount();
        if (duoSt['code'] != 200) throw StateError('room status unavailable');
        final duoData = duoSt['data'] as Map?;
        if (duoData != null && duoData['inRoom'] == true) {
          final roomInfo = duoData['roomInfo'] as Map? ?? {};
          final rid = (roomInfo['roomId'] ?? '').toString();
          if (rid.isNotEmpty &&
              !'${roomInfo['roomType']}'.startsWith('MULTI')) {
            final users = _parseRoomUsers(roomInfo);
            final uid = api.currentUser?.userId ?? 0;
            state = state.copyWith(
              mode: TogetherMode.neteaseDuo,
              roomId: rid,
              roomName: '网易云官方双人一起听',
              inviteLink: _share(rid, '$uid'),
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
        statusText: restoreOnly
            ? '未找到可恢复的房间，请确认两个客户端使用同一账号且房间仍在。'
            : invites.isEmpty
            ? '暂未在私信中发现新的一起听邀请（也可直接粘贴官方邀请链接加入）'
            : '发现 ${invites.length} 条来自好友的一起听邀请',
        busy: false,
      );
    } catch (_) {
      if (epoch != _epoch) return;
      state = state.copyWith(
        statusText: restoreOnly ? '暂时无法恢复房间，请检查登录和网络后重试' : '检查邀请失败，请检查网络后重试',
        busy: false,
      );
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

  bool _sessionValid(int epoch, int? owner) {
    if (!ref.mounted || epoch != _epoch) return false;
    final api = roomApi;
    if (!api.hasCookie) return false;
    if (owner != null && owner > 0 && api.currentUser?.userId != owner) {
      return false;
    }
    return true;
  }

  bool _abortIfSessionInvalid(int epoch, int? owner) {
    if (_sessionValid(epoch, owner)) return false;
    if (ref.mounted && epoch == _epoch && state.busy) {
      state = state.copyWith(busy: false, statusText: '账号状态已变化，请重试');
    }
    return true;
  }

  Future<bool> _confirmMembership(
    String id, {
    required bool multi,
    required int epoch,
    required int? owner,
  }) async {
    final api = roomApi;
    for (int i = 0; i < 3; i++) {
      if (i > 0) await Future.delayed(const Duration(milliseconds: 400));
      if (_abortIfSessionInvalid(epoch, owner)) return false;
      final response = await api.listenTogetherStatus();
      if (_abortIfSessionInvalid(epoch, owner)) return false;
      final data = _checked(response);
      final info = data['roomInfo'];
      if (data['inRoom'] == true && info is Map) {
        final active = info['roomId']?.toString();
        if (active == id && ((info['roomType'] == 'MULTI_MATCH_SONG') == multi)) {
          return true;
        }
        if (active != null && active != id) {
          state = state.copyWith(
            busy: false,
            statusText: '账号仍在另一个房间，请先刷新并退出原房间后重试',
          );
          return false;
        }
      }
    }
    state = state.copyWith(busy: false, statusText: '网易云未确认加入该房间，请检查邀请是否有效');
    return false;
  }

  // ==================== 1. Official NetEase Duo Room ====================

  Future<void> createNeteaseDuoRoom() async {
    final api = roomApi;
    if (!api.hasCookie) {
      state = state.copyWith(statusText: '请先登录网易云账号再创建双人一起听');
      return;
    }
    if (state.inRoom || state.busy) return;
    final epoch = _epoch;
    final owner = api.currentUser?.userId;
    state = state.copyWith(busy: true, statusText: '正在创建网易云官方双人一起听...');
    try {
      final res = await api.listenTogetherCreateRoom();
      if (_abortIfSessionInvalid(epoch, owner)) return;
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
      final shareUrl = _share(roomId, '$uid');
      state = state.copyWith(
        mode: TogetherMode.neteaseDuo,
        roomId: roomId,
        roomName: '网易云官方双人一起听',
        inviteLink: shareUrl,
        members: [_selfMember(isHost: true)],
        statusText: '已创建官方双人房间，复制邀请链接发送给好友即可加入',
        busy: false,
      );
      _startDuoSyncLoop(host: true);
    } catch (_) {
      if (ref.mounted && epoch == _epoch) {
        state = state.copyWith(busy: false, statusText: '创建失败，请检查网络后重试');
      }
    }
  }

  Future<void> acceptNeteaseDuoInvite({
    required String roomId,
    required String inviterId,
  }) async {
    final api = roomApi;
    if (!api.hasCookie) {
      state = state.copyWith(statusText: '请先登录网易云账号再接受邀请');
      return;
    }
    if (state.inRoom || state.busy) return;
    final epoch = _epoch;
    final owner = api.currentUser?.userId;
    state = state.copyWith(busy: true, statusText: '正在加入官方双人一起听...');
    try {
      final res = await api.listenTogetherAccept(
        roomId: roomId.trim(),
        inviterId: inviterId.trim(),
      );
      if (_abortIfSessionInvalid(epoch, owner)) return;
      final code = (res['code'] as num?)?.toInt() ?? 0;
      if (code != 200 ||
          res['data'] == false ||
          (res['data'] is Map && res['data']['success'] == false)) {
        state = state.copyWith(
          busy: false,
          statusText: '加入失败（${_extractErrorReason(res, '房间可能已关闭')}）',
        );
        return;
      }
      if (!await _confirmMembership(
        roomId.trim(),
        multi: false,
        epoch: epoch,
        owner: owner,
      )) {
        return;
      }
      if (_abortIfSessionInvalid(epoch, owner)) return;
      state = state.copyWith(
        mode: TogetherMode.neteaseDuo,
        roomId: roomId.trim(),
        roomName: '网易云官方双人一起听',
        inviteLink: _share(roomId.trim(), inviterId.trim()),
        members: [_selfMember(isHost: false)],
        statusText: '已加入网易云官方双人一起听，正在同步歌单...',
        busy: false,
      );
      _startDuoSyncLoop();
    } catch (_) {
      if (ref.mounted && epoch == _epoch) {
        state = state.copyWith(busy: false, statusText: '加入失败，请检查网络后重试');
      }
    }
  }

  Future<void> createNeteaseMultiRoom({bool allowStrangerMatch = false}) async {
    final api = roomApi;
    if (!api.hasCookie) {
      state = state.copyWith(statusText: '请先登录网易云账号再创建多人一起听');
      return;
    }
    if (state.inRoom || state.busy) return;
    final epoch = _epoch;
    final owner = api.currentUser?.userId;
    state = state.copyWith(busy: true, statusText: '正在创建多人一起听房间...');
    try {
      final currentSongId = _validCurrentSongId();
      final res = await api.multiListenCreate(
        songId: currentSongId,
        allowStrangerMatch: allowStrangerMatch,
      );
      if (_abortIfSessionInvalid(epoch, owner)) return;
      final code = (res['code'] as num?)?.toInt() ?? 0;
      var info = _extractMultiRoomInfo(res);
      if (code == 200 && info.roomId.isEmpty && info.success) {
        final statusRes = await api.multiListenStatus();
        if (_abortIfSessionInvalid(epoch, owner)) return;
        info = _extractMultiRoomInfo(statusRes);
      }

      if (code != 200 ||
          info.roomId.isEmpty ||
          (res['data'] as Map?)?['success'] == false) {
        state = state.copyWith(
          busy: false,
          statusText: '创建多人房间失败（${_extractErrorReason(res, '请先播放一首歌曲后重试')}）',
        );
        return;
      }

      final uid = api.currentUser?.userId ?? 0;
      final shareUrl = _share(info.roomId, '$uid', multi: true);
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
    } catch (_) {
      if (ref.mounted && epoch == _epoch) {
        state = state.copyWith(busy: false, statusText: '创建多人房间失败，请检查网络连接');
      }
    }
  }

  Future<void> matchNeteaseMultiRoom() async {
    final api = roomApi;
    if (!api.hasCookie) {
      state = state.copyWith(statusText: '请先登录网易云账号以匹配多人一起听');
      return;
    }
    if (state.inRoom || state.busy) return;
    final epoch = _epoch;
    final owner = api.currentUser?.userId;
    state = state.copyWith(busy: true, statusText: '正在匹配多人一起听房间...');
    try {
      final currentSongId = _validCurrentSongId();
      final res = await api.multiListenMatch(songId: currentSongId);
      if (_abortIfSessionInvalid(epoch, owner)) return;
      final code = (res['code'] as num?)?.toInt() ?? 0;
      var info = _extractMultiRoomInfo(res);
      if (code == 200 && info.roomId.isEmpty) {
        await Future.delayed(const Duration(milliseconds: 600));
        if (_abortIfSessionInvalid(epoch, owner)) return;
        final statusRes = await api.multiListenStatus();
        if (_abortIfSessionInvalid(epoch, owner)) return;
        info = _extractMultiRoomInfo(statusRes);
      }
      if (code != 200 ||
          info.roomId.isEmpty ||
          (res['data'] as Map?)?['success'] == false) {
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
        inviteLink: _share(info.roomId, '$uid', multi: true),
        members: [_selfMember(isHost: false)],
        statusText: '已匹配进入多人一起听房间',
        busy: false,
      );
      _startMultiSyncLoop();
    } catch (_) {
      if (ref.mounted && epoch == _epoch) {
        state = state.copyWith(busy: false, statusText: '匹配失败，请检查网络连接');
      }
    }
  }

  Future<void> acceptNeteaseMultiInvite({
    required String roomId,
    required String inviterUid,
  }) async {
    final api = roomApi;
    if (!api.hasCookie) {
      state = state.copyWith(statusText: '请先登录网易云账号再加入多人一起听');
      return;
    }
    if (state.inRoom || state.busy) return;
    final epoch = _epoch;
    final owner = api.currentUser?.userId;
    state = state.copyWith(busy: true, statusText: '正在加入多人一起听...');
    try {
      final res = await api.multiListenJoin(
        roomId: roomId.trim(),
        inviterUid: inviterUid.trim(),
      );
      if (_abortIfSessionInvalid(epoch, owner)) return;
      final code = (res['code'] as num?)?.toInt() ?? 0;
      if (code != 200 ||
          res['data'] == false ||
          (res['data'] is Map && res['data']['success'] == false)) {
        state = state.copyWith(
          busy: false,
          statusText: '加入多人房间失败（${_extractErrorReason(res, '房间可能已关闭')}）',
        );
        return;
      }
      if (!await _confirmMembership(
        roomId.trim(),
        multi: true,
        epoch: epoch,
        owner: owner,
      )) {
        return;
      }
      if (_abortIfSessionInvalid(epoch, owner)) return;
      var info = _extractMultiRoomInfo(res);
      if (info.chatRoomId.isEmpty) {
        final statusRes = await api.multiListenStatus();
        if (_abortIfSessionInvalid(epoch, owner)) return;
        final stInfo = _extractMultiRoomInfo(statusRes);
        if (stInfo.chatRoomId.isNotEmpty) {
          info = (
            roomId: info.roomId.isNotEmpty ? info.roomId : stInfo.roomId,
            chatRoomId: stInfo.chatRoomId,
            success: true,
          );
        }
      }
      final targetRoomId = roomId.trim();
      final selfUid = api.currentUser?.userId ?? 0;
      final shareInviter = selfUid > 0 ? '$selfUid' : inviterUid.trim();
      state = state.copyWith(
        mode: TogetherMode.neteaseMulti,
        roomId: targetRoomId,
        chatRoomId: info.chatRoomId,
        roomName: '多人一起听',
        inviteLink: _share(targetRoomId, shareInviter, multi: true),
        members: [_selfMember(isHost: false)],
        statusText: '已加入多人一起听房间',
        busy: false,
      );
      _startMultiSyncLoop();
    } catch (_) {
      if (ref.mounted && epoch == _epoch) {
        state = state.copyWith(busy: false, statusText: '加入多人房间失败，请检查网络连接');
      }
    }
  }

  /// Smart parser for both NetEase official Duo and Multi-person invite links.
  Future<void> joinFromAnyInvite(String rawInput) async {
    if (state.busy || state.inRoom) return;
    state = state.copyWith(busy: true, statusText: '正在识别网易云邀请…');
    try {
      final invite = await TogetherInvite.parse(rawInput);
      if (!ref.mounted) return;
      if (invite == null) {
        state = state.copyWith(
          busy: false,
          statusText: '未识别到网易云一起听邀请，请粘贴完整分享内容',
        );
        return;
      }
      if (invite.inviter == roomApi.currentUser?.userId.toString()) {
        state = state.copyWith(
          busy: false,
          statusText: '这是当前账号的邀请。请用另一个账号加入，或刷新恢复房间。',
        );
        return;
      }
      state = state.copyWith(busy: false);
      if (invite.multi) {
        await acceptNeteaseMultiInvite(
          roomId: invite.roomId,
          inviterUid: invite.inviter,
        );
      } else {
        await acceptNeteaseDuoInvite(
          roomId: invite.roomId,
          inviterId: invite.inviter,
        );
      }
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(busy: false, statusText: '解析邀请失败，请检查网络或粘贴长链接');
      }
    }
  }

  void _checkAction(Map response) {
    final data = _checked(response);
    if (response['result'] == false ||
        response['success'] == false ||
        data['result'] == false ||
        (data['code'] != null && data['code'] != 200)) {
      throw StateError('room action rejected');
    }
  }

  Future<bool> sendMultiChatMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty ||
        state.mode != TogetherMode.neteaseMulti ||
        state.sending ||
        _leaving) {
      return false;
    }
    final epoch = _epoch;
    final room = state.roomId;
    var chat = state.chatRoomId;
    state = state.copyWith(sending: true, sendFailed: false);
    try {
      if (chat.isEmpty) {
        final status = await roomApi.multiListenStatus();
        if (epoch != _epoch) return false;
        _checkAction(status);
        final info = _extractMultiRoomInfo(status);
        if (info.roomId != room || info.chatRoomId.isEmpty) {
          throw StateError('chat unavailable');
        }
        chat = info.chatRoomId;
        state = state.copyWith(chatRoomId: chat);
      }
      final res = await roomApi.multiListenChatSend(
        chatRoomId: chat,
        roomId: room,
        text: trimmed,
      );
      if (epoch != _epoch) return false;
      _checkAction(res);
      state = state.copyWith(
        sending: false,
        messages: [
          ...state.messages,
          TogetherChatMessage(
            sender: _selfMember(isHost: false).name,
            text: trimmed,
            time: DateTime.now(),
          ),
        ],
      );
      return true;
    } catch (_) {
      if (epoch == _epoch) {
        state = state.copyWith(sending: false, sendFailed: true);
      }
      return false;
    }
  }

  // ==================== Sync Loops ====================

  void _startDuoSyncLoop({bool host = false}) => _startSync(false, host);
  void _startMultiSyncLoop() => _startSync(true, false);

  void _startSync(bool multi, bool host) {
    _stopLoops();
    final epoch = _epoch;
    final h = roomPlayer;
    _attached = true;
    _clock = RoomClock();
    _appliedMulti = null;
    _multiEnded = false;
    _duoHost = host;
    _duoChecks = 0;
    _localPause = false;
    _operationPending = false;
    _requested.clear();
    _votes.clear();
    _lastQueue = '';
    _lastSyncedSongId = '';
    _playlistVersion = 0;
    _clientSeq = 0;
    _writes = Future.value();
    _suppressRemoteBroadcast = false;
    h.roomControl = (action) {
      if (epoch != _epoch) return;
      if (multi && action == 'ENDED') {
        _multiEnded = true;
        return;
      }
      if (_suppressRemoteBroadcast) return;
      if (multi) {
        if (action == 'PAUSE' || action == 'PLAY') {
          _localPause = action == 'PAUSE';
        }
        return;
      }
      _send(action);
    };
    if (multi) {
      h.roomRequest = _request;
      h.roomNext = skipRoomSong;
    } else {
      _queueSub = h.queue.skip(1).listen((_) {
        if (epoch == _epoch && !_suppressRemoteBroadcast) _send('QUEUE');
      });
      if (host) _send('GOTO');
    }
    unawaited(_poll(epoch, multi));
  }

  void _send(String action) {
    _duoChecks = 0;
    final h = roomPlayer;
    final id = cloudId(h.mediaItem.value?.id);
    if (id.isEmpty && action != 'QUEUE') return;
    final ids = h.queue.value
        .map((m) => cloudId(m.id))
        .where((s) => s.isNotEmpty)
        .take(200)
        .toList();
    if (id.isNotEmpty && action != 'QUEUE' && !ids.contains(id)) {
      ids.insert(0, id);
    }
    final playing =
        action == 'PLAY' ||
        (action != 'PAUSE' && h.playbackState.value.playing);
    final pos = h.currentPosition.inMilliseconds;
    final epoch = _epoch;
    final room = state.roomId;
    _localRevision++;
    _writes = _writes
        .then((_) async {
          if (epoch != _epoch) return;
          final api = roomApi;
          final uid = api.currentUser?.userId;
          final signature = ids.join(',');
          if (ids.isNotEmpty && uid != null && signature != _lastQueue) {
            final res = await api.listenTogetherSyncPlaylist(
              roomId: room,
              userId: uid,
              version: ++_playlistVersion,
              songIds: ids,
            );
            if (epoch != _epoch) return;
            _checked(res);
            _lastQueue = signature;
          }
          if (action == 'QUEUE') return;
          final res = await api.listenTogetherPlayCommand(
            roomId: room,
            commandType: action,
            progressMs: pos,
            playStatus: playing ? 'PLAY' : 'PAUSE',
            formerSongId: _lastSyncedSongId.isEmpty ? '-1' : _lastSyncedSongId,
            targetSongId: id,
            clientSeq: ++_clientSeq,
          );
          if (epoch != _epoch) return;
          _checked(res);
          _lastSyncedSongId = id;
        })
        .catchError((Object e) {
          if (epoch == _epoch) {
            state = state.copyWith(statusText: '同步操作未确认，请检查网络或房间状态');
          }
        });
  }

  Map _checked(Map response) {
    final data = response['data'];
    if (response['code'] != 200 ||
        data == false ||
        (data is Map && data['success'] == false)) {
      throw StateError('room request rejected');
    }
    return data is Map ? data : {};
  }

  Future<void> _request(String id) async {
    if (cloudId(id).isEmpty) {
      _emitNotice('一起听仅支持网易云曲目，播放本地文件请先退出房间', isError: true);
      return;
    }
    if (_clock.current?.song == id ||
        state.waiting.any((t) => t.id == id) ||
        (_requested[id]?.isAfter(DateTime.now()) ?? false)) {
      _emitNotice('这首歌正在播放或已在待播队列中');
      return;
    }
    await _operate(id, false);
  }

  Future<void> upSong(RoomTrack track) async {
    if (state.mode != TogetherMode.neteaseMulti ||
        _operationPending ||
        track.biz == '0' ||
        _votes.containsKey(track.biz) ||
        !state.waiting.any(
          (t) => t.biz == track.biz && t.id == track.id && !t.voted,
        )) {
      return;
    }
    final epoch = _epoch;
    _operationPending = true;
    try {
      final res = await roomApi.multiListenUpSong(
        roomId: state.roomId,
        songId: track.id,
        bizId: track.biz,
      );
      if (epoch != _epoch) return;
      if (_isMultiOpRejected(res)) {
        state = state.copyWith(
          statusText: _extractErrorReason(res, '房间未接受这次投票'),
        );
        return;
      }
      _votes[track.biz] = track.votes + 1;
      state = state.copyWith(
        statusText: '已投票，待播顺序由房间决定',
        waiting: state.waiting.map(_withVote).toList(),
      );
      await _refreshQueue(epoch).catchError((Object _) {});
    } catch (_) {
      if (epoch == _epoch) state = state.copyWith(statusText: '投票未确认，请刷新房间队列');
    } finally {
      if (epoch == _epoch) _operationPending = false;
    }
  }

  Future<bool> removeSong(RoomTrack track) async {
    if (state.mode != TogetherMode.neteaseMulti ||
        _operationPending ||
        track.biz == '0' ||
        track.biz.isEmpty) {
      return false;
    }
    if (_clock.current?.biz == track.biz) {
      _emitNotice('正在播放的歌曲无法删除，请使用申请切歌', isError: true);
      return false;
    }
    if (!state.waiting.any((t) => t.biz == track.biz && t.id == track.id)) {
      return false;
    }
    final uid = selfUserId;
    if (uid.isEmpty || track.rcmdUid != uid) {
      _emitNotice('只能删除自己推荐的歌曲', isError: true);
      return false;
    }
    final epoch = _epoch;
    final owner = roomApi.currentUser?.userId;
    _operationPending = true;
    try {
      final res = await roomApi.multiListenRemoveSong(
        roomId: state.roomId,
        songId: track.id,
        bizId: track.biz,
      );
      if (epoch != _epoch || roomApi.currentUser?.userId != owner) {
        return false;
      }
      if (_isMultiOpRejected(res)) {
        _emitNotice(
          _extractErrorReason(res, '未能删除这首歌曲，请刷新房间队列后重试'),
          isError: true,
        );
        return false;
      }
      _votes.remove(track.biz);
      _requested.remove(track.id);
      state = state.copyWith(
        waiting: state.waiting
            .where((t) => !(t.biz == track.biz && t.id == track.id))
            .toList(),
      );
      _emitNotice(
        track.title.isNotEmpty
            ? '已从待播队列移除《${track.title}》'
            : '已从待播队列移除该歌曲',
      );
      await _refreshQueue(epoch).catchError((Object _) {});
      return true;
    } catch (_) {
      if (epoch == _epoch) {
        _emitNotice('删除未确认，请检查网络后重试', isError: true);
      }
      return false;
    } finally {
      if (epoch == _epoch) _operationPending = false;
    }
  }

  Future<void> refreshMultiQueue() async {
    if (state.mode != TogetherMode.neteaseMulti) return;
    await _refreshQueue(_epoch).catchError((Object _) {});
  }

  RoomTrack _withVote(RoomTrack t) {
    final count = _votes[t.biz];
    return count == null || t.voted ? t : t.asVoted(count);
  }

  Future<void> skipRoomSong() async {
    final live = _clock.current;
    if (live != null) await _operate(live.song, true);
  }

  Future<void> _operate(String song, bool skip) async {
    if (state.mode != TogetherMode.neteaseMulti || _operationPending) return;
    _operationPending = true;
    final epoch = _epoch;
    final api = roomApi;
    try {
      final res = skip
          ? await api.multiListenNextSong(
              roomId: state.roomId,
              songId: song,
              bizId: _clock.current!.biz,
            )
          : await api.multiListenAddSong(roomId: state.roomId, songId: song);
      if (epoch != _epoch) return;
      if (_isMultiOpRejected(res)) {
        _emitNotice(
          _extractErrorReason(res, skip ? '房间未允许切歌' : '房间未接受推歌'),
          isError: true,
        );
        return;
      }
      _checked(res);
      if (!skip) {
        _requested.removeWhere((_, until) => until.isBefore(DateTime.now()));
        _requested[song] = DateTime.now().add(const Duration(seconds: 30));
      }
      if (skip) {
        _emitNotice('已提交切歌请求，等待房间确认');
      } else {
        state = state.copyWith(statusText: '已提交推歌请求');
      }
      await _refreshQueue(epoch).catchError((Object _) {});
      if (epoch == _epoch && !skip) {
        final title = _knownSongTitle(song);
        if (state.waiting.any((t) => t.id == song)) {
          _emitNotice(
            title.isNotEmpty ? '已将《$title》加入一起听待播队列' : '歌曲已加入房间待播队列',
          );
        } else {
          _emitNotice(
            title.isNotEmpty ? '已推送《$title》到一起听房间' : '已提交推歌请求',
          );
        }
      }
    } catch (_) {
      if (epoch == _epoch) {
        _emitNotice(
          skip ? '未能切歌，请检查房间权限' : '推歌未确认，请检查房间队列',
          isError: true,
        );
      }
    } finally {
      if (epoch == _epoch) _operationPending = false;
    }
  }

  Future<void> _refreshQueue(int epoch) async {
    final generation = ++_queueGeneration;
    final roomId = state.roomId;
    final liveBiz = _clock.current?.biz ?? '0';
    final seenBiz = <String>{if (liveBiz != '0') liveBiz};
    final seenCursors = <String>{};
    final waiting = <RoomTrack>[];
    RoomTrack? playingEntry;
    var cursor = '';
    const maxPages = 25;

    for (var pageIndex = 0; pageIndex < maxPages; pageIndex++) {
      final response = await roomApi.multiListenQueue(roomId, cursor: cursor);
      if (epoch != _epoch || generation != _queueGeneration) return;
      final data = _checked(response);
      playingEntry ??= RoomTrack.playingTrack(data, liveBiz);
      waiting.addAll(RoomTrack.waiting(data, liveBiz, seenBiz: seenBiz));
      final page = RoomTrack.queuePage(data);
      if (!page.more || !seenCursors.add(page.cursor)) {
        break;
      }
      cursor = page.cursor;
    }

    if (epoch != _epoch || generation != _queueGeneration) return;
    _votes.removeWhere((biz, _) => !waiting.any((track) => track.biz == biz));

    final currentLive = _clock.current;
    final activeBiz = currentLive?.biz ?? liveBiz;
    final nextRcmdUid = playingEntry != null && playingEntry.rcmdUid.isNotEmpty
        ? playingEntry.rcmdUid
        : (currentLive != null && currentLive.owner.isNotEmpty
              ? currentLive.owner
              : (activeBiz == state.currentSongBiz
                    ? state.currentSongRcmdUid
                    : ''));
    final nextRcmdName =
        playingEntry != null && playingEntry.rcmdNickname.isNotEmpty
        ? playingEntry.rcmdNickname
        : (activeBiz == state.currentSongBiz ? state.currentSongRcmdName : '');

    state = state.copyWith(
      waiting: waiting.map(_withVote).toList(),
      currentSongBiz: activeBiz,
      currentSongRcmdUid: nextRcmdUid,
      currentSongRcmdName: nextRcmdName,
    );
    unawaited(_preloadMultiWaiting(epoch, waiting));
  }

  Future<void> _preloadMultiWaiting(int epoch, List<RoomTrack> waiting) async {
    if (epoch != _epoch || waiting.isEmpty) return;
    final upcoming = waiting.take(2).map((t) => t.id).toList();
    final missingMeta = upcoming
        .where((id) => !_preloadedTracks.containsKey(id))
        .toList();
    if (missingMeta.isNotEmpty) {
      try {
        final details = await roomApi.songDetailsByIds(missingMeta);
        if (epoch != _epoch) return;
        for (final item in details) {
          _preloadedTracks[item.id] = item;
        }
      } catch (_) {}
    }
    if (epoch != _epoch) return;
    for (final id in upcoming) {
      if (_preloadedUrls.add(id)) {
        try {
          unawaited(roomApi.preloadPlayInfo(id));
        } catch (_) {}
      }
    }
  }

  String _connectionText(int members, bool hasTrack) {
    if (members < 2) return '等待好友加入 · 请使用另一个网易云账号打开邀请';
    return hasTrack ? '已连接网易云房间 · 正在跟随播放' : '已连接，等待房间播放';
  }

  void _expired() {
    final invites = state.inboxInvites;
    _stopLoops();
    state = ListenTogetherState(
      inboxInvites: invites,
      statusText: '一起听房间已关闭或已离开',
    );
  }

  Future<void> _poll(
    int epoch,
    bool multi, {
    int tick = 0,
    int errors = 0,
  }) async {
    if (epoch != _epoch) return;
    final api = roomApi;
    final room = state.roomId;
    final h = roomPlayer;
    final rev = _localRevision;
    var failures = 0;
    try {
      if (!multi) await _writes;
      if (epoch != _epoch) return;
      final result = multi
          ? await api.multiListenHeartbeat(room)
          : await api.listenTogetherGetPlaylist(room);
      if (epoch != _epoch) return;
      if (result['code'] == 488) {
        _expired();
        return;
      }
      final data = _checked(result);
      if (data['roomInfoDTO']?['roomClosed'] == true) {
        _expired();
        return;
      }
      final live = multi ? RoomPlayback.multi(data) : RoomPlayback.duo(data);
      final ids = multi ? <String>[] : RoomPlayback.playlist(data);
      if (!multi) {
        final versions = data['playlist']?['version'];
        if (versions is List) {
          for (final v in versions.whereType<Map>()) {
            if ('${v['userId']}' == '${api.currentUser?.userId}') {
              _playlistVersion = max(
                _playlistVersion,
                int.tryParse('${v['version']}') ?? 0,
              );
            }
          }
        }
      }
      if (live != null && rev == _localRevision) {
        if (!multi && live.seq > 0 && live.seq < (_clock.current?.seq ?? 0)) {
          return;
        }
        final changed = _clock.accept(
          live,
          multi: multi,
          nowMs: result['_roomTimeMs'] as int?,
        );
        if (multi) {
          final bizChanged = live.biz != state.currentSongBiz;
          if (bizChanged ||
              (live.owner.isNotEmpty && state.currentSongRcmdUid.isEmpty)) {
            RoomTrack? queuedMatch;
            for (final t in state.waiting) {
              if (t.biz == live.biz && t.biz != '0') {
                queuedMatch = t;
                break;
              }
            }
            final nextUid = live.owner.isNotEmpty
                ? live.owner
                : (queuedMatch?.rcmdUid ??
                      (bizChanged ? '' : state.currentSongRcmdUid));
            final nextName = queuedMatch != null &&
                    queuedMatch.rcmdNickname.isNotEmpty
                ? queuedMatch.rcmdNickname
                : (bizChanged ? '' : state.currentSongRcmdName);
            state = state.copyWith(
              currentSongBiz: live.biz,
              currentSongRcmdUid: nextUid,
              currentSongRcmdName: nextName,
            );
            if (bizChanged && tick > 0) {
              unawaited(_refreshQueue(epoch).catchError((Object _) {}));
            }
          }
        }
        // Another official client can issue commands under the same account.
        // Deduplicate the server sequence, never discard all commands by UID.
        if (!multi && changed) _duoChecks = 0;
        if (multi || changed || ids.join(',') != _lastQueue || errors > 0) {
          await _apply(
            epoch,
            rev,
            live,
            ids,
            multi,
            follow: multi || changed || errors > 0,
          );
        }
        if (epoch != _epoch || rev != _localRevision) return;
        // Repeated duo commands have the same seq while the playhead advances.
        // Recheck after loading, without broadcasting our correction to the host.
        if (!multi &&
            _duoChecks > 0 &&
            live.playing &&
            live.song == h.mediaItem.value?.id &&
            !h.switchingTrack &&
            h.playbackState.value.processingState ==
                AudioProcessingState.ready) {
          if (!changed) _duoChecks--;
          final expected = Duration(milliseconds: _clock.position);
          if ((expected - h.currentPosition).inMilliseconds > 600 &&
              (h.currentDuration <= Duration.zero ||
                  expected < h.currentDuration)) {
            _suppressRemoteBroadcast = true;
            try {
              await h.seek(expected);
            } finally {
              if (epoch == _epoch) _suppressRemoteBroadcast = false;
            }
            if (epoch != _epoch || rev != _localRevision) return;
          }
        }
      }
      if (epoch != _epoch) return;
      if (tick % 3 == 0 || errors > 0) {
        if (multi) {
          unawaited(_refreshQueue(epoch).catchError((Object _) {}));
          unawaited(_refreshMultiUsers(epoch));
        } else {
          final response = await api.listenTogetherStatus();
          if (epoch != _epoch) return;
          final status = _checked(response);
          final info = status['roomInfo'] as Map? ?? {};
          if (status['inRoom'] == false ||
              (info['roomId'] != null && info['roomId'].toString() != room)) {
            _expired();
            return;
          }
          final users = _parseRoomUsers(info);
          if (users.isNotEmpty) {
            final countChanged = users.length != state.members.length;
            // An official app joining late starts from the last command position.
            // Publish a fresh playhead once, when the other account appears.
            final isHost =
                _duoHost ||
                info['creatorId']?.toString() ==
                    api.currentUser?.userId.toString();
            if (isHost &&
                state.members.length < 2 &&
                users.length >= 2 &&
                !h.switchingTrack &&
                rev == _localRevision &&
                (live == null || live.owner == '${api.currentUser?.userId}')) {
              _send(h.playbackState.value.playing ? 'seek' : 'PAUSE');
            }
            state = state.copyWith(
              members: users,
              statusText: countChanged
                  ? _connectionText(users.length, live != null)
                  : null,
            );
          }
          final song = cloudId(h.mediaItem.value?.id);
          if (song.isNotEmpty) {
            final heartbeat = await api.listenTogetherHeartbeat(
              roomId: room,
              songId: song,
              playStatus: h.playbackState.value.playing ? 'PLAY' : 'PAUSE',
              progressMs: h.currentPosition.inMilliseconds,
            );
            if (epoch != _epoch) return;
            _checked(heartbeat);
          }
        }
      }
      if (epoch == _epoch && (errors > 0 || tick == 0)) {
        state = state.copyWith(
          statusText: _connectionText(state.members.length, live != null),
        );
      }
    } catch (_) {
      failures = errors + 1;
      if (epoch == _epoch) {
        state = state.copyWith(statusText: '同步暂时中断，正在重试（$failures）');
      }
    } finally {
      if (epoch == _epoch) {
        _syncTimer = Timer(
          Duration(
            milliseconds: failures == 0
                ? (multi ? 2000 : 1500)
                : min(15000, 2000 * failures),
          ),
          () => _poll(epoch, multi, tick: tick + 1, errors: failures),
        );
      }
    }
  }

  Future<void> _apply(
    int epoch,
    int rev,
    RoomPlayback live,
    List<String> ids,
    bool multi, {
    required bool follow,
  }) async {
    final h = roomPlayer;
    final prev = h.mediaItem.value?.id;
    if (h.switchingTrack) throw StateError('player loading');
    final target = follow ? live.song : prev;
    if (target == null || cloudId(target).isEmpty) return;
    // A song can be queued twice. The queue entry, not the heartbeat
    // version or playedTime, distinguishes a repeat from a stale update.
    final previous = _appliedMulti;
    final newEntry =
        multi &&
        previous != null &&
        (previous.song != target ||
            (previous.biz != '0' &&
                live.biz != '0' &&
                previous.biz != live.biz));
    if (multi && previous != null && !newEntry) {
      if (_multiEnded) return;
      // The server can reset playedTime one poll before local EOF.
      final duration = h.currentDuration;
      if (live.position < 3000 &&
          duration.inSeconds >= 10 &&
          h.currentPosition >= duration - const Duration(seconds: 3)) {
        return;
      }
    }
    final desired = ids.isEmpty && !multi && _lastQueue.isNotEmpty
        ? _lastQueue.split(',')
        : ids;
    final tracks = <String, MediaItem>{
      ..._preloadedTracks,
      for (final t in h.queue.value) t.id: t,
    };
    final wanted = desired.take(200).toList();
    if (!wanted.contains(target)) wanted.insert(0, target);
    final missing = wanted.where((id) => !tracks.containsKey(id)).toList();
    if (missing.isNotEmpty) {
      for (final t in await roomApi.songDetailsByIds(missing)) {
        tracks[t.id] = t;
      }
    }
    if (epoch != _epoch || rev != _localRevision) return;
    if (!tracks.containsKey(target)) throw StateError('song unavailable');
    final list = wanted.map((id) => tracks[id]).whereType<MediaItem>().toList();
    final index = list.indexWhere((t) => t.id == target);
    final play = live.playing && (!_localPause || !multi);
    final position = Duration(milliseconds: max(0, _clock.position));
    final title = 'together-${state.roomId}';
    _suppressRemoteBroadcast = true;
    try {
      if (follow &&
          (prev != target ||
              newEntry ||
              (multi && previous == null && _multiEnded) ||
              h.playbackState.value.processingState ==
                  AudioProcessingState.idle)) {
        if (multi) _multiEnded = false;
        // When a multi-room track has just started (~0.8s–3.2s due to poll
        // latency), begin cleanly at 0:00 instead of clipping the opening 2s.
        final startPosition =
            multi &&
                position.inMilliseconds >= 800 &&
                position.inMilliseconds <= 3200
            ? Duration.zero
            : position;
        await h.updateQueue(
          list,
          index: index,
          queueName: title,
          position: startPosition,
          autoPlay: play,
          fromRoom: true,
        );
        if (epoch != _epoch || rev != _localRevision) return;
        if (multi &&
            play &&
            !h.playbackState.value.playing &&
            h.playbackState.value.processingState !=
                AudioProcessingState.idle) {
          _localPause = true;
        }
        if (!multi && play) _duoChecks = 1;
        if (h.playbackState.value.processingState ==
            AudioProcessingState.idle) {
          state = state.copyWith(statusText: '当前歌曲无法播放，请检查账号试听权限');
          return;
        }
      } else {
        if (!listEquals(
          h.queue.value.map((m) => m.id).toList(),
          list.map((m) => m.id).toList(),
        )) {
          h.replaceRoomQueue(list, index, title);
        }
        if (follow) {
          if (multi && _multiEnded) return;
          if (!play && h.playbackState.value.playing) await h.pause();
          if (epoch != _epoch || (multi && _multiEnded)) return;
          final driftToleranceMs = multi
              ? (h.currentPosition < const Duration(seconds: 12) ? 3000 : 2400)
              : 600;
          if ((h.currentPosition - position).inMilliseconds.abs() >
                  driftToleranceMs &&
              !(multi && _localPause) &&
              (h.currentDuration <= Duration.zero ||
                  position < h.currentDuration)) {
            await h.seek(position);
          }
          if (epoch != _epoch) return;
          if (multi && _multiEnded) return;
          if (play && !h.playbackState.value.playing) await h.play();
          if (!multi && play && epoch == _epoch && rev == _localRevision) {
            _duoChecks = 1;
          }
        }
      }
      if (epoch == _epoch) {
        if (multi && (live.biz != '0' || previous == null || newEntry)) {
          _appliedMulti = live;
        }
        _lastSyncedSongId = target;
        _lastQueue = wanted.join(',');
      }
    } finally {
      if (epoch == _epoch) _suppressRemoteBroadcast = false;
    }
  }

  Future<void> _refreshMultiUsers(int epoch) async {
    final api = roomApi;
    try {
      final userRes = await api.multiListenUserList(state.roomId);
      final userData = userRes['data'] as Map? ?? {};
      final rawUsers =
          (userData['multiLtRoomUserDTOList'] ??
                  userData['roomUsers'] ??
                  userData['users'] ??
                  [])
              as List;
      final members = rawUsers
          .whereType<Map>()
          .where((u) => u["leave"] != true)
          .map((u) {
            final profile = (u['userProfile'] as Map?) ?? u;
            return TogetherMember(
              id: (profile['userId'] ?? u['userId'] ?? '').toString(),
              name: (profile['nickname'] ?? u['nickname'] ?? '听友').toString(),
              avatar: (profile['avatarUrl'] ?? u['avatarUrl'] ?? '').toString(),
              isHost: u['role'] == 1 || u['isCreator'] == true,
            );
          })
          .toList();

      if (epoch != _epoch) return;
      if (members.isNotEmpty) {
        state = state.copyWith(
          members: members,
          statusText: members.length != state.members.length
              ? _connectionText(members.length, _clock.current != null)
              : null,
        );
      }
      final chatRes = await api.multiListenChatHistory(state.roomId);
      final chatList = ((chatRes['data'] as Map?)?['msgs'] as List? ?? [])
          .whereType<Map>()
          .map(
            (m) => TogetherChatMessage(
              sender: ((m['fromUser'] as Map?)?['nickname'] ?? '房间成员')
                  .toString(),
              text: (m['msg'] ?? m['content'] ?? '').toString(),
              time: DateTime.fromMillisecondsSinceEpoch(
                (m['time'] as num?)?.toInt() ??
                    DateTime.now().millisecondsSinceEpoch,
              ),
            ),
          )
          .where((m) => m.text.isNotEmpty)
          .toList();

      if (epoch == _epoch && chatList.isNotEmpty) {
        state = state.copyWith(messages: chatList);
      }
    } catch (_) {
      // Member and chat endpoints must not interrupt playback.
    }
  }

  bool _leaving = false;
  Future<void> leaveRoom() async {
    if (_leaving || !state.inRoom) return;
    final epoch = _epoch;
    _leaving = true;
    state = state.copyWith(busy: true, statusText: '正在退出房间…');
    try {
      final response = state.mode == TogetherMode.neteaseDuo
          ? await roomApi.listenTogetherEnd(state.roomId)
          : await roomApi.multiListenLeave(state.roomId);
      if (epoch != _epoch) return;
      if (response['code'] == 488) {
        _expired();
        return;
      }
      _checkAction(response);
    } catch (_) {
      if (epoch == _epoch) {
        state = state.copyWith(busy: false, statusText: '未能确认退出，请检查网络后重试');
      }
      return;
    } finally {
      if (epoch == _epoch) _leaving = false;
    }
    _stopLoops();
    state = ListenTogetherState(
      inboxInvites: state.inboxInvites,
      statusText: '已退出一起听房间',
    );
  }

  void _stopLoops() {
    _leaving = false;
    _syncTimer?.cancel();
    _syncTimer = null;
    _epoch++;
    _queueSub?.cancel();
    _queueSub = null;
    _preloadedTracks.clear();
    _preloadedUrls.clear();
    if (_attached) {
      final h = roomPlayer;
      h.roomControl = null;
      h.roomRequest = null;
      h.roomNext = null;
      _attached = false;
    }
  }
}

final listenTogetherProvider =
    NotifierProvider<ListenTogetherNotifier, ListenTogetherState>(
      ListenTogetherNotifier.new,
    );
