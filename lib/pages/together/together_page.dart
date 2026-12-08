import 'package:mikazsukis_playlist/common/listen_together_service.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';
import 'package:mikazsukis_playlist/router/app_router.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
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
  final TextEditingController _chatController = TextEditingController();
  bool _manualIsMulti = true;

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
    final hasLogin = NeteaseApiService().hasCookie;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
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
                  '与好友实时同步听歌，支持双人与多人房间，可与网易云音乐客户端直接互通',
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
              ],
            ),
            FilledButton.tonalIcon(
              onPressed: state.busy ? null : () => notifier.refreshInboxInvites(),
              icon: const Icon(Icons.mark_email_unread_outlined, size: 18),
              label: const Text('刷新状态与邀请'),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Status Banner
        AnimatedContainer(
          duration: const Duration(milliseconds: 240),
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
                    color:
                        state.inRoom ? cs.onPrimaryContainer : cs.onSurface,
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
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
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
                          state.mode == TogetherMode.neteaseMulti
                              ? '多人一起听'
                              : '双人一起听',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: cs.onPrimary,
                          ),
                        ),
                      ),
                      Text(
                        state.roomName,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => notifier.leaveRoom(),
                        icon: const Icon(Icons.exit_to_app_rounded, size: 18),
                        label: const Text('退出房间'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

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
                              _copyText(state.inviteLink, '官方邀请链接'),
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text('复制邀请链接'),
                        ),
                      ],
                    ),
                  ],

                  if (state.mode == TogetherMode.neteaseMulti) ...[
                    const Divider(height: 26),
                    Text(
                      '多人房间实时消息',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 160,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: state.messages.isEmpty
                          ? Center(
                              child: Text(
                                '暂无消息，打个招呼吧~',
                                style: TextStyle(color: cs.onSurfaceVariant),
                              ),
                            )
                          : ListView.builder(
                              itemCount: state.messages.length,
                              itemBuilder: (context, idx) {
                                final m = state.messages[idx];
                                return Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 3),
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
                              notifier.sendMultiChatMessage(v);
                              _chatController.clear();
                            },
                            decoration: const InputDecoration(
                              hintText: '在官方多人房间发送消息...',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () {
                            notifier.sendMultiChatMessage(_chatController.text);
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
                            : () => notifier.joinFromAnyInvite(
                                  'roomId=${inv.roomId}&inviterId=${inv.inviterId}',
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

        // Official Duo & Official Multi-Person Cards (equal height on desktop)
        LayoutBuilder(
          builder: (context, constraints) {
            final sideBySide = constraints.maxWidth >= 680;
            final multiCard = Card(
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
                          '多人一起听',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '创建好友多人房间或参与随机匹配，和多位听友同步切歌、推歌并实时互动聊天。',
                      style: TextStyle(
                        fontSize: 13,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (!hasLogin)
                      OutlinedButton.icon(
                        onPressed: () => context.push(AppRouter.login),
                        icon: const Icon(Icons.login_rounded, size: 18),
                        label: const Text('登录后可用'),
                      )
                    else
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: state.busy
                                ? null
                                : () => notifier.createNeteaseMultiRoom(
                                      allowStrangerMatch: false,
                                    ),
                            icon: const Icon(Icons.group_add_rounded, size: 18),
                            label: const Text('创建好友多人房'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: state.busy
                                ? null
                                : () => notifier.matchNeteaseMultiRoom(),
                            icon:
                                const Icon(Icons.auto_awesome_rounded, size: 18),
                            label: const Text('随机匹配'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            );
            final duoCard = Card(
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
                          '双人一起听',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '经典 1v1 一起听，生成邀请链接发给好友，双方实时同步歌单、切歌、暂停与播放进度。',
                      style: TextStyle(
                        fontSize: 13,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (!hasLogin)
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
                        icon:
                            const Icon(Icons.favorite_border_rounded, size: 18),
                        label: const Text('创建双人一起听'),
                      ),
                  ],
                ),
              ),
            );
            if (sideBySide) {
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: multiCard),
                    const SizedBox(width: 16),
                    Expanded(child: duoCard),
                  ],
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                multiCard,
                const SizedBox(height: 16),
                duoCard,
              ],
            );
          },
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
                  '粘贴好友分享的网易云一起听链接即可自动识别并加入。',
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _inviteInputController,
                        decoration: const InputDecoration(
                          hintText: '粘贴网易云一起听邀请链接...',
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
                const SizedBox(height: 10),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(
                    '通过房间号与好友 ID 手动加入',
                    style: TextStyle(
                      fontSize: 13,
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  children: [
                    Row(
                      children: [
                        SegmentedButton<bool>(
                          segments: const [
                            ButtonSegment(value: true, label: Text('多人房')),
                            ButtonSegment(value: false, label: Text('双人房')),
                          ],
                          selected: {_manualIsMulti},
                          onSelectionChanged: (s) =>
                              setState(() => _manualIsMulti = s.first),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _roomIdController,
                            decoration: const InputDecoration(hintText: '房间号'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _inviterIdController,
                            decoration: const InputDecoration(hintText: '好友 ID'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: state.busy
                              ? null
                              : () {
                                  if (_manualIsMulti) {
                                    notifier.acceptNeteaseMultiInvite(
                                      roomId: _roomIdController.text,
                                      inviterUid: _inviterIdController.text,
                                    );
                                  } else {
                                    notifier.acceptNeteaseDuoInvite(
                                      roomId: _roomIdController.text,
                                      inviterId: _inviterIdController.text,
                                    );
                                  }
                                },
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
