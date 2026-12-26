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
      subtitle: desktopPlayer
          ? ListenableBuilder(
              listenable: playerKeys,
              builder: (_, _) {
                final localText =
                    '程序内${playerKeys.localEnabled ? "已开启" : "已关闭"}';
                if (!playerKeys.supportsGlobalHotkeys) {
                  return Text('$localText · 全局快捷键暂不支持当前系统');
                }
                final globalText = '全局${playerKeys.global ? "已开启" : "已关闭"}';
                return Text('$localText · $globalText');
              },
            )
          : const Text('连接外接键盘后可在程序内使用'),
      trailing: const Icon(Icons.chevron_right_rounded),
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
      trailing: const Icon(Icons.chevron_right_rounded),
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

Future<void> _record(
  BuildContext context,
  PlayerAction a,
  ShortcutScope scope,
) async {
  final global = scope.isGlobal;
  final id = playerKeys.slot(a, global);
  playerKeys.recording = true;
  try {
    await playerKeys.refresh();
    if (!context.mounted) return;
    String? error;
    final modHint = Platform.isMacOS
        ? 'Ctrl / Option(Alt) / Shift / ⌘'
        : 'Ctrl / Alt / Shift / Win';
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
            if (v == null || (global && v < 256)) {
              update(
                () => error = global
                    ? '全局快捷键必须包含修饰键（$modHint）与字母、数字、方向键或 F 键组合'
                    : '请使用修饰键组合，或直接按 Space / F1–F12',
              );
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
            title: Text('${scope.label} · ${a.label}'),
            content: Text(
              error ??
                  (global
                      ? '请按下新的全局快捷键（需含 $modHint 修饰键）\nBackspace 清除，Esc 取消'
                      : '请按下新的程序内快捷键（支持 Space / F1–F12 或组合键）\nBackspace 清除，Esc 取消'),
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
    if (key != null) {
      await playerKeys.bind(id, key);
    }
  } finally {
    playerKeys.recording = false;
    await playerKeys.refresh();
  }
}

class _Keys extends StatefulWidget {
  const _Keys();

  @override
  State<_Keys> createState() => _KeysState();
}

class _KeysState extends State<_Keys> {
  ShortcutScope _scope = ShortcutScope.inApp;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final supportsGlobal = playerKeys.supportsGlobalHotkeys;
    final supportsMedia = playerKeys.supportsMediaKeys;
    final isGlobalTab = _scope == ShortcutScope.global;
    final activeForScope = isGlobalTab
        ? playerKeys.global
        : playerKeys.localEnabled;

    Widget bindingButton(PlayerAction a, ShortcutScope scope) {
      final global = scope.isGlobal;
      final slotId = playerKeys.slot(a, global);
      final used = global && playerKeys.occupied.contains(slotId);
      final keyVal = playerKeys.value(a, global);
      return OutlinedButton(
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          backgroundColor: used
              ? cs.errorContainer
              : cs.surfaceContainerHighest.withValues(
                  alpha: activeForScope ? 1.0 : 0.55,
                ),
          foregroundColor: used
              ? cs.onErrorContainer
              : cs.onSurface.withValues(alpha: activeForScope ? 1.0 : 0.65),
          side: BorderSide(color: used ? cs.error : cs.outlineVariant),
        ),
        onPressed: () => _record(context, a, scope),
        child: Text(
          '${chordLabel(keyVal)}${used ? " · 热键被占用" : ""}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListenableBuilder(
          listenable: playerKeys,
          builder: (_, _) => SingleChildScrollView(
            padding: const EdgeInsets.all(20),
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
                      onPressed: () => playerKeys.reset(scope: _scope),
                      child: Text(
                        isGlobalTab ? '恢复全局默认' : '恢复程序内默认',
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Md3eConnectedButtonGroup<ShortcutScope>(
                  selected: _scope,
                  segments: const [
                    Md3eSegment(
                      value: ShortcutScope.inApp,
                      icon: Icons.web_asset_rounded,
                      label: '程序内快捷键',
                    ),
                    Md3eSegment(
                      value: ShortcutScope.global,
                      icon: Icons.public_rounded,
                      label: '全局快捷键',
                    ),
                  ],
                  onSelected: (next) => setState(() => _scope = next),
                ),
                const SizedBox(height: 14),
                Material(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!isGlobalTab) ...[
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              '启用程序内快捷键',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(_scope.description),
                            value: playerKeys.localEnabled,
                            onChanged: playerKeys.setLocalEnabled,
                          ),
                        ] else if (supportsGlobal) ...[
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              '启用全局快捷键',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(_scope.description),
                            value: playerKeys.global,
                            onChanged: (v) => playerKeys.enable(false, v),
                          ),
                          if (supportsMedia)
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('使用系统媒体键'),
                              subtitle: Text(
                                playerKeys.occupied.any(
                                      (s) =>
                                          s.startsWith('media.') || s == 'stop',
                                    )
                                    ? '部分媒体键被占用'
                                    : '播放 / 暂停、上一首、下一首、停止',
                              ),
                              value: playerKeys.media,
                              onChanged: (v) => playerKeys.enable(true, v),
                            ),
                          if (playerKeys.occupied.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: TextButton.icon(
                                onPressed: playerKeys.refresh,
                                icon: const Icon(
                                  Icons.refresh_rounded,
                                  size: 18,
                                ),
                                label: const Text('重新注册被占用的按键'),
                              ),
                            ),
                        ] else ...[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: 20,
                                color: cs.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  desktopPlayer
                                      ? '当前系统暂不支持应用级全局快捷键注册，可在桌面环境系统快捷键中绑定；程序内快捷键已完整可用。'
                                      : '移动端不支持后台全局快捷键，连接外接键盘后可在「程序内快捷键」中使用。',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (!isGlobalTab || supportsGlobal) ...[
                  const SizedBox(height: 14),
                  for (final a in PlayerAction.values)
                    if (a.supported)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 5,
                              child: Text(
                                a.label,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: activeForScope
                                      ? cs.onSurface
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 6,
                              child: bindingButton(a, _scope),
                            ),
                          ],
                        ),
                      ),
                ],
                if (supportsGlobal) ...[
                  const Divider(height: 24),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: playerKeys.reset,
                      child: const Text('恢复全部默认快捷键'),
                    ),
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
