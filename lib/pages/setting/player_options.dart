import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../common/player_keys.dart';
import '../../widgets/md3e_components.dart';

Future<void> showEffects(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    scrollable: true,
    title: const Text('歌词动效与光效'),
    content: ListenableBuilder(
      listenable: playerKeys,
      builder: (_, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('歌词动效可叠加，也可全部关闭。'),
          for (final e in LyricEffect.values)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(e.label),
              value: playerKeys.effects.contains(e),
              onChanged: (_) => playerKeys.toggleEffect(e),
            ),
          const Divider(),
          for (final light in PlayerGlow.values)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(light.label),
              value: playerKeys.lights.contains(light),
              onChanged: (enabled) => playerKeys.setGlow(light, enabled),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('完成')),
    ],
  ),
);

List<Widget> buildPlayerOptionTiles(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  return [
    ListTile(
      leading: Md3eIconBadge(
        icon: Icons.keyboard_rounded,
        backgroundColor: cs.primaryContainer,
        foregroundColor: cs.onPrimaryContainer,
      ),
      title: const Text('快捷键'),
      subtitle: desktopPlayer ? null : const Text('连接外接键盘后可在应用内使用'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () =>
          showDialog<void>(context: context, builder: (_) => const _Keys()),
    ),
    ListTile(
      leading: Md3eIconBadge(
        icon: Icons.motion_photos_on_rounded,
        backgroundColor: cs.secondaryContainer,
        foregroundColor: cs.onSecondaryContainer,
      ),
      title: const Text('歌词动效与光效'),
      subtitle: ListenableBuilder(
        listenable: playerKeys,
        builder: (_, _) => Text(
          playerKeys.effects.isEmpty
              ? '仅高亮'
              : playerKeys.effects.map((e) => e.label).join(' · '),
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showEffects(context),
    ),
  ];
}

class PlayerOptions extends StatelessWidget {
  const PlayerOptions({super.key});
  @override
  Widget build(BuildContext context) =>
      Column(children: buildPlayerOptionTiles(context));
}

Future<void> _record(BuildContext context, PlayerAction a, bool global) async {
  final id = playerKeys.slot(a, global);
  playerKeys.recording = true;
  try {
    await playerKeys.refresh();
    if (!context.mounted) return;
    String? error;
    final key = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => Focus(
          autofocus: true,
          onKeyEvent: (_, e) {
            if (e is! KeyDownEvent) return KeyEventResult.handled;
            if (e.logicalKey == LogicalKeyboardKey.escape) {
              Navigator.pop(ctx);
              return KeyEventResult.handled;
            }
            if (e.logicalKey == LogicalKeyboardKey.backspace) {
              Navigator.pop(ctx, 0);
              return KeyEventResult.handled;
            }
            if (e.logicalKey.synonyms.any(
              {
                LogicalKeyboardKey.control,
                LogicalKeyboardKey.alt,
                LogicalKeyboardKey.shift,
                LogicalKeyboardKey.meta,
              }.contains,
            )) {
              return KeyEventResult.handled;
            }
            final v = currentChord(e);
            if (v == null || global && v < 256) {
              update(() => error = '请使用修饰键和字母、数字、方向键或 F 键组合');
            } else {
              final msg = playerKeys.conflict(id, v);
              if (msg != null) {
                update(() => error = '${chordLabel(v)} · $msg');
              } else {
                Navigator.pop(ctx, v);
              }
            }
            return KeyEventResult.handled;
          },
          child: AlertDialog(
            title: Text(a.label),
            content: Text(
              error ?? '按下新的${global ? "全局" : ""}快捷键\nBackspace 清除，Esc 取消',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, 0),
                child: const Text('清除'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
            ],
          ),
        ),
      ),
    );
    if (key != null) await playerKeys.bind(id, key);
  } finally {
    playerKeys.recording = false;
    await playerKeys.refresh();
  }
}

class _Keys extends StatelessWidget {
  const _Keys();
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final win = Platform.isWindows;
    Widget field(PlayerAction a, bool system) {
      final used = playerKeys.occupied.contains(playerKeys.slot(a, system));
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            backgroundColor: used
                ? cs.errorContainer
                : cs.surfaceContainerHighest,
            foregroundColor: used ? cs.onErrorContainer : cs.onSurface,
            side: BorderSide(color: used ? cs.error : cs.outlineVariant),
          ),
          onPressed: () => _record(context, a, system),
          child: Text(
            '${chordLabel(playerKeys.value(a, system))}${used ? " · 热键被占用" : ""}',
          ),
        ),
      );
    }

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 790),
        child: ListenableBuilder(
          listenable: playerKeys,
          builder: (_, _) => SingleChildScrollView(
            padding: EdgeInsets.all(win ? 24 : 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '快捷键',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: playerKeys.reset,
                      child: const Text('恢复默认'),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Table(
                  columnWidths: const {0: FlexColumnWidth(.72)},
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  children: [
                    TableRow(
                      children: [
                        const Text('功能说明'),
                        const Text('  应用内快捷键'),
                        if (win) const Text('  全局快捷键'),
                      ],
                    ),
                    for (final a in PlayerAction.values)
                      if (a.supported)
                        TableRow(
                          children: [
                            Text(a.label),
                            field(a, false),
                            if (win) field(a, true),
                          ],
                        ),
                  ],
                ),
                if (win) ...[
                  const Divider(),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('启用全局快捷键'),
                    subtitle: const Text('播放器在后台时也能响应'),
                    value: playerKeys.global,
                    onChanged: (v) => playerKeys.enable(false, v!),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('使用系统媒体键'),
                    subtitle: Text(
                      playerKeys.occupied.any(
                            (s) => s.startsWith('media.') || s == 'stop',
                          )
                          ? '部分媒体键被占用'
                          : '播放 / 暂停、上一首、下一首、停止',
                    ),
                    value: playerKeys.media,
                    onChanged: (v) => playerKeys.enable(true, v!),
                  ),
                  if (playerKeys.occupied.isNotEmpty)
                    TextButton(
                      onPressed: playerKeys.refresh,
                      child: const Text('重新注册被占用的按键'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
