part of 'together_page.dart';

bool _duoFull(ListenTogetherState room) =>
    room.mode == TogetherMode.neteaseDuo && room.members.length >= 2;

class _FriendPicker extends ConsumerStatefulWidget {
  const _FriendPicker({required this.roomId});
  final String roomId;
  @override
  ConsumerState<_FriendPicker> createState() => _FriendPickerState();
}

class _FriendPickerState extends ConsumerState<_FriendPicker> {
  final api = NeteaseApiService();
  late final int uid = api.currentUser?.userId ?? 0;
  final friends = <int, NeteaseUser>{};
  final sent = <int>{};
  int? next = 0;
  bool loading = false;
  int? sending;
  String search = '', error = '', feedback = '';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (loading || next == null) return;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      for (int i = 0; i < 5 && next != null; i++) {
        final page = await api.listenFriends(uid, next!);
        if (!mounted) return;
        for (final u in page.users) {
          friends[u.userId] = u;
        }
        next = page.next;
        if (page.users.isNotEmpty) break;
      }
    } catch (_) {
      error = uid == 0 ? '请先登录网易云账号' : '未能读取好友列表，请重试或复制邀请链接。';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> invite(NeteaseUser user) async {
    if (sending != null || sent.contains(user.userId)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('发送一起听邀请？'),
        content: Text(
          '将通过网易云私信向「${user.nickname}」（UID ${user.userId}）发送当前房间的邀请链接。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('发送邀请'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    final room = ref.read(listenTogetherProvider);
    if (room.roomId != widget.roomId ||
        room.busy ||
        _duoFull(room) ||
        room.members.any((m) => m.id == '${user.userId}') ||
        api.currentUser?.userId != uid) {
      setState(() => feedback = '账号或房间状态已变化，请重新打开邀请。');
      return;
    }
    setState(() {
      sending = user.userId;
      feedback = '';
    });
    try {
      final success = await api.sendListenInvite(
        uid,
        user.userId,
        room.inviteLink,
      );
      if (success) {
        sent.add(user.userId);
        feedback = '已向 ${user.nickname} 发送邀请';
      } else {
        feedback = '网易云未接受邀请，请检查私信权限或复制邀请链接。';
      }
    } catch (_) {
      feedback = '未确认是否发送成功，请先查看网易云私信。';
    } finally {
      if (mounted) setState(() => sending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = ref.watch(listenTogetherProvider);
    final closed = room.roomId != widget.roomId || _duoFull(room);
    final list = friends.values
        .where(
          (u) =>
              u.nickname.toLowerCase().contains(search) ||
              u.userId.toString().contains(search),
        )
        .toList();
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '网易云好友 · 互相关注',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const CloseButton(),
                ],
              ),
              if (closed)
                const Expanded(child: Center(child: Text('房间已变更或已满')))
              else ...[
                TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: '搜索已加载的昵称或 UID',
                  ),
                  onChanged: (v) =>
                      setState(() => search = v.trim().toLowerCase()),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: list.length + 1,
                    itemBuilder: (context, i) {
                      if (i == list.length) {
                        return Column(
                          children: [
                            if (loading)
                              const LinearProgressIndicator()
                            else ...[
                              if (error.isNotEmpty)
                                Text(error)
                              else if (list.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.all(18),
                                  child: Text('暂无匹配的互关好友'),
                                ),
                              if (next != null)
                                TextButton(
                                  onPressed: load,
                                  child: Text(error.isEmpty ? '加载更多好友' : '重试'),
                                ),
                            ],
                          ],
                        );
                      }
                      final u = list[i];
                      final id = u.userId;
                      final here = room.members.any((m) => m.id == '$id');
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: u.avatarUrl.isEmpty
                            ? const CircleAvatar(
                                child: Icon(Icons.person_outline_rounded),
                              )
                            : ClipOval(
                                child: CachedImage(
                                  imageUrl: u.avatarUrl,
                                  width: 40,
                                  height: 40,
                                  borderRadius: 20,
                                  pWidth: 100,
                                  pHeight: 100,
                                ),
                              ),
                        title: Text(
                          u.nickname,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          'UID $id',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: TextButton(
                          onPressed:
                              here ||
                                  sent.contains(id) ||
                                  sending != null ||
                                  room.busy
                              ? null
                              : () => invite(u),
                          child: Text(
                            here
                                ? '在房间'
                                : sent.contains(id)
                                ? '已邀请'
                                : sending == id
                                ? '发送中'
                                : '邀请',
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (feedback.isNotEmpty) Text(feedback),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
