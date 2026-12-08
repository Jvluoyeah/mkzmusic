import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:bujuan_music/common/bujuan_music_handler.dart';
import 'package:bujuan_music/common/netease_api_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum TogetherMode {
  none,
  neteaseDuo, // NetEase official 2-person Listen Together
  partyHost, // Built-in multi-person WebSocket party host
  partyGuest, // Built-in multi-person WebSocket party guest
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

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'avatar': avatar,
        'isHost': isHost,
      };

  factory TogetherMember.fromJson(Map<String, dynamic> json) => TogetherMember(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '听众').toString(),
        avatar: (json['avatar'] ?? '').toString(),
        isHost: json['isHost'] == true,
      );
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
  Timer? _neteaseHeartbeatTimer;
  int _clientSeq = 1;
  int _playlistVersion = 1;
  String _lastSyncedSongId = '';
  bool _suppressRemoteBroadcast = false;

  // Multi-person WebSocket Party Host / Guest
  HttpServer? _partyServer;
  final Map<WebSocket, TogetherMember> _partyClients = {};
  WebSocket? _guestSocket;
  StreamSubscription<MediaItem?>? _mediaSub;
  StreamSubscription<PlaybackState>? _stateSub;
  Timer? _partyPeriodicSync;

  @override
  ListenTogetherState build() {
    ref.onDispose(() {
      _cleanupAll();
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

  Future<void> refreshInboxInvites() async {
    state = state.copyWith(busy: true);
    try {
      final api = NeteaseApiService();
      final invites = await api.fetchIncomingListenInvites();
      // Also check if already inside an active NetEase Listen Together room
      if (!state.inRoom && api.hasCookie) {
        final status = await api.listenTogetherStatus();
        final data = status['data'] as Map?;
        if (data != null && data['inRoom'] == true) {
          final roomInfo = data['roomInfo'] as Map? ?? {};
          final rid = (roomInfo['roomId'] ?? '').toString();
          if (rid.isNotEmpty) {
            final users = (roomInfo['roomUsers'] as List? ?? [])
                .whereType<Map>()
                .map(
                  (u) => TogetherMember(
                    id: (u['userId'] ?? '').toString(),
                    name: (u['nickname'] ?? '好友').toString(),
                    avatar: (u['avatarUrl'] ?? '').toString(),
                    isHost: u['userId'] == roomInfo['creatorId'],
                  ),
                )
                .toList();
            final uid = api.currentUser?.userId ?? 0;
            state = state.copyWith(
              mode: TogetherMode.neteaseDuo,
              roomId: rid,
              roomName: '网易云双人一起听',
              inviteLink:
                  'https://st.music.163.com/listen-together/share/?roomId=$rid&inviterId=$uid',
              members: users,
              inboxInvites: invites,
              statusText: '已恢复网易云一起听房间',
              busy: false,
            );
            _startNeteaseSyncLoops();
            return;
          }
        }
      }
      state = state.copyWith(
        inboxInvites: invites,
        statusText: invites.isEmpty
            ? '暂未在私信中发现新的一起听邀请（可直接粘贴邀请链接加入）'
            : '发现 ${invites.length} 条来自好友的一起听邀请',
        busy: false,
      );
    } catch (e) {
      state = state.copyWith(statusText: '检查邀请失败: $e', busy: false);
    }
  }

  // ==================== 1. NetEase Official Duo Listen Together ====================

  Future<void> createNeteaseDuoRoom() async {
    final api = NeteaseApiService();
    if (!api.hasCookie) {
      state = state.copyWith(statusText: '请先登录网易云账号再创建官方一起听房间');
      return;
    }
    await leaveRoom();
    state = state.copyWith(busy: true, statusText: '正在创建网易云一起听房间...');
    try {
      final res = await api.listenTogetherCreateRoom();
      final code = (res['code'] as num?)?.toInt() ?? 0;
      final data = res['data'] as Map? ?? {};
      final roomInfo = data['roomInfo'] as Map? ?? {};
      final roomId = (roomInfo['roomId'] ?? data['roomId'] ?? '').toString();
      if (code != 200 || roomId.isEmpty) {
        state = state.copyWith(
          busy: false,
          statusText:
              '创建失败 (${res['message'] ?? res['msg'] ?? 'code=$code'})',
        );
        return;
      }
      final uid = api.currentUser?.userId ?? 0;
      final shareUrl =
          'https://st.music.163.com/listen-together/share/?roomId=$roomId&inviterId=$uid';
      state = state.copyWith(
        mode: TogetherMode.neteaseDuo,
        roomId: roomId,
        roomName: '网易云双人一起听',
        inviteLink: shareUrl,
        members: [_selfMember(isHost: true)],
        statusText: '已创建网易云一起听房间，复制邀请链接发送给好友即可加入',
        busy: false,
      );
      _startNeteaseSyncLoops();
    } catch (e) {
      state = state.copyWith(busy: false, statusText: '创建失败: $e');
    }
  }

  Future<void> acceptNeteaseInvite({
    required String roomId,
    required String inviterId,
  }) async {
    final api = NeteaseApiService();
    if (!api.hasCookie) {
      state = state.copyWith(statusText: '请先登录网易云账号再接受官方一起听邀请');
      return;
    }
    await leaveRoom();
    state = state.copyWith(busy: true, statusText: '正在加入一起听房间...');
    try {
      final res = await api.listenTogetherAccept(
        roomId: roomId.trim(),
        inviterId: inviterId.trim(),
      );
      final code = (res['code'] as num?)?.toInt() ?? 0;
      if (code != 200) {
        state = state.copyWith(
          busy: false,
          statusText:
              '加入失败 (${res['message'] ?? res['msg'] ?? '房间可能已过期 code=$code'})',
        );
        return;
      }
      state = state.copyWith(
        mode: TogetherMode.neteaseDuo,
        roomId: roomId.trim(),
        roomName: '网易云双人一起听',
        inviteLink:
            'https://st.music.163.com/listen-together/share/?roomId=${roomId.trim()}&inviterId=${inviterId.trim()}',
        members: [_selfMember(isHost: false)],
        statusText: '已加入网易云一起听房间，正在同步播放列表...',
        busy: false,
      );
      _startNeteaseSyncLoops();
      await _pullNeteaseRoomPlaylist(roomId.trim());
    } catch (e) {
      state = state.copyWith(busy: false, statusText: '加入失败: $e');
    }
  }

  Future<void> _pullNeteaseRoomPlaylist(String roomId) async {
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
          await BujuanMusicHandler().updateQueue(
            tracks,
            index: 0,
            queueName: 'together-$roomId',
          );
          _suppressRemoteBroadcast = false;
        }
      }
    } catch (e) {
      debugPrint('_pullNeteaseRoomPlaylist error: $e');
    }
  }

  void _startNeteaseSyncLoops() {
    _neteaseHeartbeatTimer?.cancel();
    _attachLocalPlaybackListeners();

    _neteaseHeartbeatTimer =
        Timer.periodic(const Duration(seconds: 4), (_) async {
      if (state.mode != TogetherMode.neteaseDuo || state.roomId.isEmpty) return;
      final handler = BujuanMusicHandler();
      final media = handler.mediaItem.value;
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
          final roomInfo = data['roomInfo'] as Map? ?? {};
          final users = (roomInfo['roomUsers'] as List? ?? [])
              .whereType<Map>()
              .map(
                (u) => TogetherMember(
                  id: (u['userId'] ?? '').toString(),
                  name: (u['nickname'] ?? '好友').toString(),
                  avatar: (u['avatarUrl'] ?? '').toString(),
                  isHost: u['userId'] == roomInfo['creatorId'],
                ),
              )
              .toList();
          if (users.isNotEmpty) {
            state = state.copyWith(
              members: users,
              statusText: '网易云一起听进行中 · ${users.length} 人在线',
            );
          }
        }
      } catch (_) {}
    });
  }

  // ==================== 2. Multi-Person Party Room (WebSocket) ====================

  Future<String> _findLanIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !addr.address.startsWith('169.254.')) {
            return addr.address;
          }
        }
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  Future<void> hostMultiPersonParty({
    String roomName = "Mikazsuki's Party",
    int port = 9848,
  }) async {
    await leaveRoom();
    state = state.copyWith(busy: true, statusText: '正在启动多人一起听房间...');
    try {
      final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
      _partyServer = server;
      final ip = await _findLanIp();
      final roomCode =
          'P${(1000 + Random().nextInt(9000))}';
      final inviteUri =
          'mikazsuki://party?host=$ip:$port&room=${Uri.encodeComponent(roomName)}&code=$roomCode';

      final hostMember = _selfMember(isHost: true);
      state = state.copyWith(
        mode: TogetherMode.partyHost,
        roomId: roomCode,
        roomName: roomName,
        inviteLink: inviteUri,
        members: [hostMember],
        messages: [
          TogetherChatMessage(
            sender: '系统',
            text: '多人房间已创建，支持不限人数同步听歌与聊天（局域网 / 内网穿透均可直连）',
            time: DateTime.now(),
          ),
        ],
        statusText: '多人房间运行中 ($ip:$port) · 1 人在线',
        busy: false,
      );

      _attachLocalPlaybackListeners();

      server.listen((HttpRequest request) async {
        if (WebSocketTransformer.isUpgradeRequest(request)) {
          final socket = await WebSocketTransformer.upgrade(request);
          _handlePartyClient(socket);
        } else {
          request.response
            ..statusCode = HttpStatus.ok
            ..write("Mikazsuki's Playlist Multi-Person Party Server")
            ..close();
        }
      });

      _partyPeriodicSync =
          Timer.periodic(const Duration(seconds: 3), (_) => _broadcastPartySync());
    } catch (e) {
      state = state.copyWith(busy: false, statusText: '启动多人房间失败: $e');
    }
  }

  void _handlePartyClient(WebSocket socket) {
    socket.listen(
      (raw) {
        try {
          final msg = jsonDecode(raw.toString()) as Map<String, dynamic>;
          final type = msg['type']?.toString() ?? '';
          if (type == 'join') {
            final member = TogetherMember(
              id: (msg['id'] ?? Random().nextInt(999999)).toString(),
              name: (msg['name'] ?? '好友').toString(),
              avatar: (msg['avatar'] ?? '').toString(),
              isHost: false,
            );
            _partyClients[socket] = member;
            _refreshHostMembers();
            _appendChat('系统', '${member.name} 加入了房间');
            _sendPartySyncTo(socket);
          } else if (type == 'chat') {
            final sender = _partyClients[socket]?.name ?? '好友';
            final text = (msg['text'] ?? '').toString().trim();
            if (text.isNotEmpty) {
              _appendChat(sender, text);
              _broadcastPacket({
                'type': 'chat',
                'sender': sender,
                'text': text,
              });
            }
          }
        } catch (_) {}
      },
      onDone: () {
        final left = _partyClients.remove(socket);
        if (left != null) {
          _refreshHostMembers();
          _appendChat('系统', '${left.name} 离开了房间');
        }
      },
      onError: (_) {
        _partyClients.remove(socket);
        _refreshHostMembers();
      },
    );
  }

  void _refreshHostMembers() {
    final all = [_selfMember(isHost: true), ..._partyClients.values];
    state = state.copyWith(
      members: all,
      statusText: '多人房间运行中 · ${all.length} 人在线',
    );
    _broadcastPacket({
      'type': 'members',
      'roomName': state.roomName,
      'members': all.map((m) => m.toJson()).toList(),
    });
  }

  Map<String, dynamic> _buildPartySyncPayload() {
    final handler = BujuanMusicHandler();
    final media = handler.mediaItem.value;
    final playing = handler.playbackState.value.playing;
    return {
      'type': 'sync',
      'roomName': state.roomName,
      'songId': media?.id ?? '',
      'title': media?.title ?? '',
      'artist': media?.artist ?? '',
      'artUrl': media?.artUri?.toString() ?? '',
      'durationMs': media?.duration?.inMilliseconds ?? 0,
      'playing': playing,
      'positionMs': handler.currentPosition.inMilliseconds,
      'members': state.members.map((m) => m.toJson()).toList(),
    };
  }

  void _sendPartySyncTo(WebSocket socket) {
    try {
      socket.add(jsonEncode(_buildPartySyncPayload()));
    } catch (_) {}
  }

  void _broadcastPartySync() {
    if (state.mode != TogetherMode.partyHost) return;
    _broadcastPacket(_buildPartySyncPayload());
  }

  void _broadcastPacket(Map<String, dynamic> packet) {
    final encoded = jsonEncode(packet);
    for (final client in _partyClients.keys.toList()) {
      try {
        client.add(encoded);
      } catch (_) {}
    }
  }

  Future<void> joinMultiPersonParty(String rawInput) async {
    await leaveRoom();
    final trimmed = rawInput.trim();
    String hostPort = trimmed;
    String roomName = '多人一起听房间';

    if (trimmed.startsWith('mikazsuki://')) {
      final uri = Uri.tryParse(trimmed);
      hostPort = uri?.queryParameters['host'] ?? '';
      roomName = uri?.queryParameters['room'] ?? roomName;
    }
    if (hostPort.isEmpty) {
      state = state.copyWith(statusText: '邀请码格式无效');
      return;
    }
    final wsUrl = hostPort.startsWith('ws://') || hostPort.startsWith('wss://')
        ? hostPort
        : 'ws://$hostPort';

    state = state.copyWith(busy: true, statusText: '正在连接多人房间 $wsUrl ...');
    try {
      final socket = await WebSocket.connect(wsUrl)
          .timeout(const Duration(seconds: 8));
      _guestSocket = socket;
      final self = _selfMember(isHost: false);

      socket.add(jsonEncode({
        'type': 'join',
        'id': self.id,
        'name': self.name,
        'avatar': self.avatar,
      }));

      state = state.copyWith(
        mode: TogetherMode.partyGuest,
        roomId: hostPort,
        roomName: roomName,
        inviteLink: trimmed,
        members: [self],
        messages: [
          TogetherChatMessage(
            sender: '系统',
            text: '已连接到多人房间 $roomName，播放进度将自动跟随房主',
            time: DateTime.now(),
          ),
        ],
        statusText: '已加入多人房间 · 正在同步',
        busy: false,
      );

      socket.listen(
        (raw) async {
          try {
            final msg = jsonDecode(raw.toString()) as Map<String, dynamic>;
            final type = msg['type']?.toString() ?? '';
            if (type == 'sync') {
              await _applyGuestSync(msg);
            } else if (type == 'members') {
              final members = (msg['members'] as List? ?? [])
                  .whereType<Map>()
                  .map(
                    (m) => TogetherMember.fromJson(Map<String, dynamic>.from(m)),
                  )
                  .toList();
              state = state.copyWith(
                members: members,
                roomName: (msg['roomName'] ?? state.roomName).toString(),
                statusText: '已加入多人房间 · ${members.length} 人在线',
              );
            } else if (type == 'chat') {
              _appendChat(
                (msg['sender'] ?? '好友').toString(),
                (msg['text'] ?? '').toString(),
              );
            }
          } catch (_) {}
        },
        onDone: () {
          if (state.mode == TogetherMode.partyGuest) {
            state = const ListenTogetherState(statusText: '房主已关闭多人房间');
          }
        },
        onError: (e) {
          state = ListenTogetherState(statusText: '多人房间连接中断: $e');
        },
      );
    } catch (e) {
      state = state.copyWith(busy: false, statusText: '连接多人房间失败: $e');
    }
  }

  Future<void> _applyGuestSync(Map<String, dynamic> msg) async {
    final members = (msg['members'] as List? ?? [])
        .whereType<Map>()
        .map((m) => TogetherMember.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    if (members.isNotEmpty) {
      state = state.copyWith(
        members: members,
        roomName: (msg['roomName'] ?? state.roomName).toString(),
        statusText: '已加入多人房间 · ${members.length} 人在线',
      );
    }

    final songId = (msg['songId'] ?? '').toString();
    if (songId.isEmpty) return;
    final playing = msg['playing'] == true;
    final remotePosMs = (msg['positionMs'] as num?)?.toInt() ?? 0;

    final handler = BujuanMusicHandler();
    final current = handler.mediaItem.value;
    _suppressRemoteBroadcast = true;
    try {
      if (current?.id != songId) {
        final item = MediaItem(
          id: songId,
          title: (msg['title'] ?? '同步曲目').toString(),
          artist: (msg['artist'] ?? '').toString(),
          duration: Duration(milliseconds: (msg['durationMs'] as num?)?.toInt() ?? 0),
          artUri: (msg['artUrl'] ?? '').toString().isNotEmpty
              ? Uri.tryParse(msg['artUrl'].toString())
              : null,
        );
        await handler.updateQueue(
          [item],
          index: 0,
          queueName: 'party-guest',
          position: Duration(milliseconds: remotePosMs),
        );
        if (!playing) {
          await handler.pause();
        }
      } else {
        final localPlaying = handler.playbackState.value.playing;
        if (playing && !localPlaying) {
          await handler.play();
        } else if (!playing && localPlaying) {
          await handler.pause();
        }
        final drift = (handler.currentPosition.inMilliseconds - remotePosMs).abs();
        if (drift > 2500) {
          await handler.seek(Duration(milliseconds: remotePosMs));
        }
      }
    } finally {
      _suppressRemoteBroadcast = false;
    }
  }

  /// Universal smart invite parser: accepts either a NetEase official invite link,
  /// a Mikazsuki multi-person invite code, or `ws://host:port`.
  Future<void> joinFromAnyInvite(String rawInput) async {
    final text = rawInput.trim();
    if (text.isEmpty) {
      state = state.copyWith(statusText: '请先粘贴邀请链接或房间码');
      return;
    }
    if (text.startsWith('mikazsuki://') ||
        text.startsWith('ws://') ||
        text.startsWith('wss://') ||
        RegExp(r'^\d+\.\d+\.\d+\.\d+:\d+$').hasMatch(text)) {
      await joinMultiPersonParty(text);
      return;
    }

    final roomMatch = RegExp(r'roomId=([A-Za-z0-9_\-]+)').firstMatch(text);
    final inviterMatch = RegExp(r'inviterId=(\d+)').firstMatch(text);
    if (roomMatch != null && inviterMatch != null) {
      await acceptNeteaseInvite(
        roomId: roomMatch.group(1)!,
        inviterId: inviterMatch.group(1)!,
      );
      return;
    }

    state = state.copyWith(
      statusText: '无法识别该邀请内容，请粘贴网易云一起听链接（含 roomId 与 inviterId）或多人房间邀请码',
    );
  }

  void sendChatMessage(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final selfName = _selfMember(isHost: state.mode == TogetherMode.partyHost).name;
    if (state.mode == TogetherMode.partyHost) {
      _appendChat(selfName, trimmed);
      _broadcastPacket({'type': 'chat', 'sender': selfName, 'text': trimmed});
    } else if (state.mode == TogetherMode.partyGuest && _guestSocket != null) {
      _appendChat(selfName, trimmed);
      try {
        _guestSocket!.add(jsonEncode({'type': 'chat', 'text': trimmed}));
      } catch (_) {}
    }
  }

  void _appendChat(String sender, String text) {
    final next = [
      ...state.messages,
      TogetherChatMessage(sender: sender, text: text, time: DateTime.now()),
    ];
    state = state.copyWith(
      messages: next.length > 80 ? next.sublist(next.length - 80) : next,
    );
  }

  void _attachLocalPlaybackListeners() {
    _mediaSub?.cancel();
    _stateSub?.cancel();
    final handler = BujuanMusicHandler();

    _mediaSub = handler.mediaItem.listen((item) async {
      if (_suppressRemoteBroadcast || item == null) return;
      if (state.mode == TogetherMode.partyHost) {
        _broadcastPartySync();
      } else if (state.mode == TogetherMode.neteaseDuo &&
          state.roomId.isNotEmpty) {
        final former = _lastSyncedSongId.isEmpty ? item.id : _lastSyncedSongId;
        _lastSyncedSongId = item.id;
        _clientSeq++;
        final uid = NeteaseApiService().currentUser?.userId ?? 0;
        final queueIds = handler.queue.value.map((e) => e.id).toList();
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
      }
    });

    _stateSub = handler.playbackState.listen((pb) async {
      if (_suppressRemoteBroadcast) return;
      if (state.mode == TogetherMode.partyHost) {
        _broadcastPartySync();
      } else if (state.mode == TogetherMode.neteaseDuo &&
          state.roomId.isNotEmpty &&
          handler.mediaItem.value != null) {
        final songId = handler.mediaItem.value!.id;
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
      }
    });
  }

  Future<void> leaveRoom() async {
    final prevMode = state.mode;
    final prevRoomId = state.roomId;
    await _cleanupAll();
    if (prevMode == TogetherMode.neteaseDuo && prevRoomId.isNotEmpty) {
      try {
        await NeteaseApiService().listenTogetherEnd(prevRoomId);
      } catch (_) {}
    }
    state = ListenTogetherState(
      inboxInvites: state.inboxInvites,
      statusText: '已退出一起听房间',
    );
  }

  Future<void> _cleanupAll() async {
    _neteaseHeartbeatTimer?.cancel();
    _neteaseHeartbeatTimer = null;
    _partyPeriodicSync?.cancel();
    _partyPeriodicSync = null;
    await _mediaSub?.cancel();
    _mediaSub = null;
    await _stateSub?.cancel();
    _stateSub = null;

    for (final client in _partyClients.keys.toList()) {
      try {
        await client.close();
      } catch (_) {}
    }
    _partyClients.clear();
    try {
      await _partyServer?.close(force: true);
    } catch (_) {}
    _partyServer = null;

    try {
      await _guestSocket?.close();
    } catch (_) {}
    _guestSocket = null;
  }
}

final listenTogetherProvider =
    NotifierProvider<ListenTogetherNotifier, ListenTogetherState>(
  ListenTogetherNotifier.new,
);
