import 'package:qr_flutter/qr_flutter.dart';
import 'package:mikazsukis_playlist/common/listen_together_service.dart';
import 'package:mikazsukis_playlist/common/together_invite.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';
import 'package:mikazsukis_playlist/router/app_router.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

part 'friend_picker.dart';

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
      if (mounted && NeteaseApiService().hasCookie) {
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
      SnackBar(content: Text('已复制$label'), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final state = ref.watch(listenTogetherProvider);
    final notifier = ref.read(listenTogetherProvider.notifier);
    ref.listen(listenTogetherProvider.select((s) => s.roomId), (
      previous,
      next,
    ) {
      if (previous != next) _chatController.clear();
    });
    Future<void> sendChat() async {
      final text = _chatController.text;
      if (await notifier.sendMultiChatMessage(text) &&
          mounted &&
          _chatController.text == text) {
        _chatController.clear();
      }
    }

    final currentMedia = ref.watch(mediaItemProvider).value;
    final hasLogin = NeteaseApiService().hasCookie;
    final compact = MediaQuery.sizeOf(context).width < 600;
    final pageH = compact ? 12.0 : 24.0;
    final cardPad = compact ? 15.0 : 22.0;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        pageH,
        compact ? 14 : 20,
        pageH,
        32 + MediaQuery.paddingOf(context).bottom,
      ),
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
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '与好友实时同步听歌，支持双人与多人房间，可与网易云音乐客户端直接互通',
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
              ],
            ),
            if (hasLogin && !state.inRoom)
              OutlinedButton.icon(
                onPressed: state.busy
                    ? null
                    : () async {
                        final restore = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('通过网易云官方客户端邀请'),
                            content: const Text(
                              '想让好友收到网易云的一起听卡片？\n\n'
                              '1. 在网易云官方客户端登录与月律相同的账号。\n'
                              '2. 创建一起听房间，在房间里直接邀请好友。\n'
                              '3. 保留房间，回到月律，点下方按钮查找房间。\n\n'
                              '提醒方式由网易云和好友的通知设置决定。月律不会重复发私信。',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx),
                                child: const Text('取消'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('查找并恢复房间'),
                              ),
                            ],
                          ),
                        );
                        if (!mounted || restore != true) return;
                        await notifier.refreshInboxInvites(restoreOnly: true);
                      },
                icon: const Icon(Icons.devices_rounded, size: 18),
                label: const Text('从网易云接回房间'),
              ),
            FilledButton.tonalIcon(
              onPressed: state.busy
                  ? null
                  : () => notifier.refreshInboxInvites(),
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
                    color: state.inRoom ? cs.onPrimaryContainer : cs.onSurface,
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
              padding: EdgeInsets.all(cardPad),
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
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      OutlinedButton.icon(
                        onPressed: state.busy ? null : notifier.leaveRoom,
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
                                if (state.mode == TogetherMode.neteaseMulti)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Builder(
                                      builder: (context) {
                                        final pusher = state
                                            .resolveRecommenderLabel(
                                              rcmdUid: state.currentSongRcmdUid,
                                              rcmdNickname:
                                                  state.currentSongRcmdName,
                                              selfUserId: notifier.selfUserId,
                                            );
                                        final avatar = state
                                            .resolveRecommenderAvatar(
                                              state.currentSongRcmdUid,
                                            );
                                        final isSystem =
                                            state.currentSongRcmdUid.isEmpty &&
                                            state.currentSongRcmdName.isEmpty;
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: cs.secondaryContainer
                                                .withValues(alpha: 0.7),
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (avatar.isNotEmpty)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        right: 5,
                                                      ),
                                                  child: ClipOval(
                                                    child: CachedImage(
                                                      imageUrl: avatar,
                                                      width: 14,
                                                      height: 14,
                                                      borderRadius: 7,
                                                      pWidth: 40,
                                                      pHeight: 40,
                                                    ),
                                                  ),
                                                )
                                              else
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        right: 4,
                                                      ),
                                                  child: Icon(
                                                    isSystem
                                                        ? Icons
                                                              .auto_awesome_rounded
                                                        : Icons.person_rounded,
                                                    size: 13,
                                                    color:
                                                        cs.onSecondaryContainer,
                                                  ),
                                                ),
                                              Flexible(
                                                child: Text(
                                                  isSystem
                                                      ? '系统推荐'
                                                      : '由 $pusher 推送',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color:
                                                        cs.onSecondaryContainer,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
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
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: state.busy || _duoFull(state)
                              ? null
                              : () => showDialog<void>(
                                  context: context,
                                  builder: (_) =>
                                      _FriendPicker(roomId: state.roomId),
                                ),
                          icon: const Icon(
                            Icons.person_add_alt_1_rounded,
                            size: 18,
                          ),
                          label: Text(_duoFull(state) ? '双人房已满' : '私信邀请好友'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () =>
                              _copyText(state.inviteLink, '官方邀请链接'),
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text('复制邀请链接'),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.qr_code_rounded, size: 18),
                          label: const Text('邀请二维码'),
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (dialogContext) => AlertDialog(
                              title: const Text('扫码加入一起听'),
                              scrollable: true,
                              content: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox.square(
                                    dimension: 230,
                                    child: QrImageView(
                                      data: state.inviteLink,
                                      backgroundColor: Colors.white,
                                      padding: const EdgeInsets.all(18),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  const Text('请用另一个网易云账号扫描邀请二维码。'),
                                  const SizedBox(height: 10),
                                  SelectableText(
                                    state.inviteLink,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dialogContext),
                                  child: const Text('关闭'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],

                  if (state.mode == TogetherMode.neteaseMulti) ...[
                    const Divider(height: 26),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '房间待播（${state.waiting.length}）',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        OutlinedButton.icon(
                          onPressed: notifier.skipRoomSong,
                          icon: const Icon(Icons.skip_next_rounded),
                          label: const Text('申请切歌'),
                        ),
                        IconButton(
                          tooltip: '刷新待播队列',
                          onPressed: notifier.refreshMultiQueue,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    const Text('选歌可推送到房间，暂停仅对本机生效；自己推送的歌曲可移除。'),
                    if (state.waiting.isNotEmpty)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 320),
                        child: ListView.builder(
                          shrinkWrap: true,
                          primary: false,
                          itemCount: state.waiting.length,
                          itemBuilder: (context, i) {
                            final t = state.waiting[i];
                            final canRemove = notifier.canRemoveSong(t);
                            final pusher = state.resolveRecommenderLabel(
                              rcmdUid: t.rcmdUid,
                              rcmdNickname: t.rcmdNickname,
                              selfUserId: notifier.selfUserId,
                            );
                            final pusherTag =
                                t.rcmdUid.isEmpty && t.rcmdNickname.isEmpty
                                ? '系统推荐'
                                : '$pusher 推送';
                            final subtitleText = t.artist.isNotEmpty
                                ? '${t.artist} · $pusherTag'
                                : pusherTag;
                            return ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              leading: SizedBox(
                                width: 28,
                                child: Text(
                                  '${i + 1}',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: cs.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (canRemove)
                                    IconButton(
                                      tooltip: '删除我推送的歌曲',
                                      onPressed: () => notifier.removeSong(t),
                                      icon: Icon(
                                        Icons.delete_outline_rounded,
                                        size: 18,
                                        color: cs.error.withValues(alpha: 0.85),
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 32,
                                        minHeight: 32,
                                      ),
                                    ),
                                  TextButton.icon(
                                    onPressed: t.voted || t.biz == '0'
                                        ? null
                                        : () => notifier.upSong(t),
                                    icon: Icon(
                                      t.voted
                                          ? Icons.check_rounded
                                          : Icons.arrow_upward_rounded,
                                      size: 16,
                                    ),
                                    label: Text(
                                      "${t.voted ? '已投' : 'UP'} ${t.votes}",
                                    ),
                                  ),
                                ],
                              ),
                              title: Text(
                                t.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                subtitleText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          },
                        ),
                      ),
                    const Divider(height: 24),
                    Text(
                      '多人房间消息',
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
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 3,
                                  ),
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
                            readOnly: state.sending,
                            onSubmitted: (_) => sendChat(),
                            decoration: InputDecoration(
                              errorText: state.sendFailed
                                  ? '发送未确认，请检查后重试'
                                  : null,
                              errorMaxLines: 2,
                              hintText: '在官方多人房间发送消息...',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: state.sending ? null : sendChat,
                          child: Text(
                            state.sending
                                ? '发送中'
                                : state.sendFailed
                                ? '重试'
                                : '发送',
                          ),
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
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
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
                                TogetherInvite(
                                  inv.roomId,
                                  inv.inviterId,
                                  multi: inv.multi,
                                ).url.toString(),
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
                padding: EdgeInsets.all(cardPad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.groups_rounded, color: cs.primary),
                        const SizedBox(width: 8),
                        Text(
                          '多人一起听',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '房间统一播放。选歌即可推送到待播队列，暂停只对本机生效。',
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
                            icon: const Icon(
                              Icons.auto_awesome_rounded,
                              size: 18,
                            ),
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
                padding: EdgeInsets.all(cardPad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.people_alt_rounded, color: cs.primary),
                        const SizedBox(width: 8),
                        Text(
                          '双人一起听',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '与一位好友共享歌单，跟随房间切歌、播放、暂停和拖动进度。',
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
                        icon: const Icon(
                          Icons.favorite_border_rounded,
                          size: 18,
                        ),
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
              children: [multiCard, const SizedBox(height: 16), duoCard],
            );
          },
        ),
        const SizedBox(height: 18),

        // Universal Accept Invite Card
        Card(
          child: Padding(
            padding: EdgeInsets.all(cardPad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '接收他人邀请 / 加入房间',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '粘贴好友分享的网易云一起听链接即可自动识别并加入。',
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                _JoinFields(
                  minWidth: 340,
                  flexible: [0],
                  children: [
                    TextField(
                      controller: _inviteInputController,
                      decoration: const InputDecoration(
                        hintText: '粘贴网易云一起听邀请链接...',
                        prefixIcon: Icon(Icons.link_rounded),
                      ),
                    ),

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
                    _JoinFields(
                      minWidth: 580,
                      flexible: [1, 2],
                      children: [
                        Md3eConnectedButtonGroup<bool>(
                          selected: _manualIsMulti,
                          segments: const [
                            Md3eSegment(value: true, label: '多人房'),
                            Md3eSegment(value: false, label: '双人房'),
                          ],
                          onSelected: (v) => setState(() => _manualIsMulti = v),
                        ),

                        TextField(
                          controller: _roomIdController,
                          decoration: const InputDecoration(hintText: '房间号'),
                        ),

                        TextField(
                          controller: _inviterIdController,
                          decoration: const InputDecoration(hintText: '好友 ID'),
                        ),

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

class _JoinFields extends StatelessWidget {
  const _JoinFields({
    required this.minWidth,
    required this.flexible,
    required this.children,
  });
  final double minWidth;
  final List<int> flexible;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth <
          minWidth * MediaQuery.textScalerOf(context).scale(14) / 14) {
        return Column(
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        );
      }
      return Row(
        spacing: 10,
        children: [
          for (final (index, child) in children.indexed)
            if (flexible.contains(index)) Expanded(child: child) else child,
        ],
      );
    },
  );
}
