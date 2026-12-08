import 'package:bujuan_music/common/listen_together_service.dart';
import 'package:bujuan_music/common/netease_api_service.dart';
import 'package:bujuan_music/pages/main/provider.dart';
import 'package:bujuan_music/router/app_router.dart';
import 'package:bujuan_music/widgets/cache_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class TogetherPage extends ConsumerStatefulWidget {
  const TogetherPage({super.key});

  @override
  ConsumerState<TogetherPage> createState() => _TogetherPageState();
}

class _TogetherPageState extends ConsumerState<TogetherPage> {
  final TextEditingController _inviteInputController = TextEditingController();
  final TextEditingController _roomIdController = TextEditingController();
  final TextEditingController _inviterIdController = TextEditingController();
  final TextEditingController _partyNameController =
      TextEditingController(text: "Mikazsuki's Party");
  final TextEditingController _chatController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (NeteaseApiService().hasCookie) {
        ref.read(listenTogetherProvider.notifier).refreshInboxInvites();
      }
    });
  }

  @override
  void dispose() {
    _inviteInputController.dispose();
    _roomIdController.dispose();
    _inviterIdController.dispose();
    _partyNameController.dispose();
    _chatController.dispose();
    super.dispose();
  }

  void _copyText(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已复制$label'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final state = ref.watch(listenTogetherProvider);
    final notifier = ref.read(listenTogetherProvider.notifier);
    final currentMedia = ref.watch(mediaItemProvider).value;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      children: [
        Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '一起听',
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  '支持网易云官方双人一起听（互通官方 App）、不限人数的多人派对房间，以及一键接收好友邀请',
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
              ],
            ),
            const Spacer(),
            FilledButton.tonalIcon(
              onPressed: state.busy ? null : () => notifier.refreshInboxInvites(),
              icon: const Icon(Icons.mark_email_unread_outlined, size: 18),
              label: const Text('刷新邀请'),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Status Banner
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: state.inRoom
                ? cs.primaryContainer.withAlpha(165)
                : cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              Icon(
                state.inRoom
                    ? Icons.podcasts_rounded
                    : Icons.headphones_rounded,
                color: state.inRoom ? cs.primary : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  state.statusText,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: state.inRoom
                        ? cs.onPrimaryContainer
                        : cs.onSurface,
                  ),
                ),
              ),
              if (state.busy)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Active Room Dashboard
        if (state.inRoom) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primary,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          state.mode == TogetherMode.neteaseDuo
                              ? '网易云双人房间'
                              : (state.mode == TogetherMode.partyHost
                                  ? '多人房间 · 房主'
                                  : '多人房间 · 听众'),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: cs.onPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          state.roomName,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => notifier.leaveRoom(),
                        icon: const Icon(Icons.exit_to_app_rounded, size: 18),
                        label: const Text('退出房间'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Members Row
                  Text(
                    '房间成员 (${state.members.length})',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: state.members.map((m) {
                      return Chip(
                        avatar: m.avatar.isNotEmpty
                            ? ClipOval(
                                child: CachedImage(
                                  imageUrl: m.avatar,
                                  width: 24,
                                  height: 24,
                                  borderRadius: 12,
                                  pWidth: 80,
                                  pHeight: 80,
                                ),
                              )
                            : const Icon(Icons.person_rounded, size: 16),
                        label: Text(m.isHost ? '${m.name} (房主)' : m.name),
                        shape: const StadiumBorder(),
                      );
                    }).toList(),
                  ),

                  if (currentMedia != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          CachedImage(
                            imageUrl: currentMedia.artUri?.toString() ?? '',
                            width: 48,
                            height: 48,
                            borderRadius: 12,
                            pWidth: 140,
                            pHeight: 140,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '正在同步：${currentMedia.title}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  currentMedia.artist ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  if (state.inviteLink.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            state.inviteLink,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton.tonalIcon(
                          onPressed: () =>
                              _copyText(state.inviteLink, '邀请链接/房间码'),
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text('复制邀请'),
                        ),
                      ],
                    ),
                  ],

                  // Multi-Person Real-Time Chat
                  if (state.mode == TogetherMode.partyHost ||
                      state.mode == TogetherMode.partyGuest) ...[
                    const Divider(height: 28),
                    Text(
                      '房间实时聊天',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 180,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: ListView.builder(
                        itemCount: state.messages.length,
                        itemBuilder: (context, idx) {
                          final m = state.messages[idx];
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${m.sender}: ',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: cs.primary,
                                    ),
                                  ),
                                  TextSpan(text: m.text),
                                ],
                              ),
                              style: const TextStyle(fontSize: 13),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _chatController,
                            onSubmitted: (v) {
                              notifier.sendChatMessage(v);
                              _chatController.clear();
                            },
                            decoration: const InputDecoration(
                              hintText: '和房间里的伙伴聊点什么...',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () {
                            notifier.sendChatMessage(_chatController.text);
                            _chatController.clear();
                          },
                          child: const Text('发送'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
        ],

        // Incoming Invites from NetEase Private Inbox
        if (state.inboxInvites.isNotEmpty) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '收到的好友一起听邀请 (${state.inboxInvites.length})',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  ...state.inboxInvites.map((inv) {
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CachedImage(
                        imageUrl: inv.inviterAvatar,
                        width: 42,
                        height: 42,
                        borderRadius: 21,
                        pWidth: 100,
                        pHeight: 100,
                      ),
                      title: Text(
                        inv.inviterName,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(inv.message),
                      trailing: FilledButton(
                        onPressed: state.busy
                            ? null
                            : () => notifier.acceptNeteaseInvite(
                                  roomId: inv.roomId,
                                  inviterId: inv.inviterId,
                                ),
                        child: const Text('接受邀请'),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
        ],

        // Create Rooms (Duo + Multi-Person)
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            // 1. NetEase Official Duo Room
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.people_alt_rounded, color: cs.primary),
                          const SizedBox(width: 8),
                          Text(
                            '双人一起听（网易云官方互通）',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '调用网易云官方一起听协议，可生成邀请链接发给使用网易云官方 App 或本播放器的好友，实时同步歌单与进度。',
                        style: TextStyle(
                          fontSize: 13,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (!NeteaseApiService().hasCookie)
                        OutlinedButton.icon(
                          onPressed: () => context.push(AppRouter.login),
                          icon: const Icon(Icons.login_rounded, size: 18),
                          label: const Text('登录后可用'),
                        )
                      else
                        FilledButton.icon(
                          onPressed: state.busy
                              ? null
                              : () => notifier.createNeteaseDuoRoom(),
                          icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                          label: const Text('创建双人一起听'),
                        ),
                    ],
                  ),
                ),
              ),
            ),

            // 2. Multi-Person Party Room
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.groups_rounded, color: cs.primary),
                          const SizedBox(width: 8),
                          Text(
                            '多人一起听派对（不限人数）',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '本机一键建房，支持多位好友同时加入（局域网 / 异地组网 / 内网穿透均可），自动同步歌曲、进度并提供实时聊天室。',
                        style: TextStyle(
                          fontSize: 13,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _partyNameController,
                        decoration: const InputDecoration(
                          hintText: '房间名称',
                          prefixIcon: Icon(Icons.meeting_room_outlined),
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: state.busy
                            ? null
                            : () => notifier.hostMultiPersonParty(
                                  roomName: _partyNameController.text.trim().isEmpty
                                      ? "Mikazsuki's Party"
                                      : _partyNameController.text.trim(),
                                ),
                        icon: const Icon(Icons.podcasts_rounded, size: 18),
                        label: const Text('创建多人派对房间'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // Universal Accept Invite Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '接收他人邀请 / 加入房间',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  '支持直接粘贴：网易云官方一起听分享链接、多人派对邀请码（mikazsuki://party?...）或 ws://IP:端口。',
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _inviteInputController,
                        decoration: const InputDecoration(
                          hintText: '粘贴邀请链接或房间码...',
                          prefixIcon: Icon(Icons.link_rounded),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: state.busy
                          ? null
                          : () => notifier.joinFromAnyInvite(
                                _inviteInputController.text,
                              ),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text('立即加入'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(
                    '手动输入网易云 roomId 与 inviterId',
                    style: TextStyle(
                      fontSize: 13,
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _roomIdController,
                            decoration: const InputDecoration(
                              hintText: 'roomId',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _inviterIdController,
                            decoration: const InputDecoration(
                              hintText: 'inviterId (邀请人 UID)',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton.tonal(
                          onPressed: state.busy
                              ? null
                              : () => notifier.acceptNeteaseInvite(
                                    roomId: _roomIdController.text,
                                    inviterId: _inviterIdController.text,
                                  ),
                          child: const Text('接受'),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
