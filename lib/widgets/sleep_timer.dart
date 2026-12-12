import 'dart:async';
import 'package:flutter/material.dart';
import '../common/mikazsuki_music_handler.dart';

class SleepTimer extends ValueNotifier<DateTime?> {
  SleepTimer(this.onExpire) : super(null);
  final VoidCallback onExpire;
  Timer? _timer;
  void schedule(Duration? duration) {
    _timer?.cancel();
    value = duration == null ? null : DateTime.now().add(duration);
    if (duration != null) {
      _timer = Timer(duration, () {
        value = null;
        onExpire();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final sleepTimer = SleepTimer(() => MikazsukiMusicHandler().pause());

Future<void> showSleepTimer(BuildContext context) async {
  final minutes = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('睡眠定时器'), subtitle: Text('到点自动暂停音乐')),
          for (final m in [10, 15, 30, 45, 60, 90])
            ListTile(title: Text('$m 分钟后'), onTap: () => Navigator.pop(ctx, m)),
          if (sleepTimer.value != null)
            ListTile(
              title: const Text('取消定时'),
              onTap: () => Navigator.pop(ctx, 0),
            ),
        ],
      ),
    ),
  );
  if (minutes == null) return;
  sleepTimer.schedule(minutes == 0 ? null : Duration(minutes: minutes));
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(minutes == 0 ? '已取消定时' : '将在 $minutes 分钟后暂停音乐')),
    );
  }
}
