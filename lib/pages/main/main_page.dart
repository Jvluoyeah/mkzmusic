import 'package:connectivity_plus/connectivity_plus.dart';
import '../../common/invite_monitor.dart';
import '../../common/windows_preferences.dart';
import 'package:mikazsukis_playlist/common/app_name.dart';
import '../../widgets/playback_seek_bar.dart';
import '../../widgets/window_header.dart';
import '../catalog.dart';
import '../../common/player_keys.dart';
import '../play/desktop_play_page.dart';
import 'package:window_manager/window_manager.dart';
import 'dart:async';
import '../../common/together_invite.dart';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show AppExitResponse;
import '../../common/platform_channels.dart';
import '../../common/windows_tray.dart';

import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/widgets/update_dialog.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/desktop_lyrics_service.dart';
import 'package:mikazsukis_playlist/common/listen_together_service.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/skin_model.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/core/motion/motion.dart';
import 'package:mikazsukis_playlist/widgets/color_picker.dart';
import 'package:mikazsukis_playlist/common/values/app_images.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';
import 'package:mikazsukis_playlist/router/app_router.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:mikazsukis_playlist/widgets/dock_progress_scrubber.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';
import 'package:mikazsukis_playlist/widgets/player_sheets.dart';
import 'package:mikazsukis_playlist/widgets/search_bar_with_suggestions.dart';
import 'package:mikazsukis_playlist/widgets/song_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class MainPage extends ConsumerStatefulWidget {
  final Widget child;

  const MainPage({super.key, required this.child});

  @override
  ConsumerState<MainPage> createState() => _MainPageState();
}

class _MainPageState extends ConsumerState<MainPage>
    with WidgetsBindingObserver {
  StreamSubscription<String>? _errorSub;
  StreamSubscription<MediaItem?>? _trayMediaSub;
  StreamSubscription<PlaybackState>? _trayStateSub;
  String _lastLinuxTraySignature = '';

  final _alerts = ListenInviteAlerts();
  late final _monitor = InviteMonitor(_checkInvites);
  StreamSubscription<List<ConnectivityResult>>? _network;
  bool _online = true;
  final FocusScopeNode _shellFocusScope = FocusScopeNode(
    debugLabel: 'MainPageScope',
  );
  final FocusNode _overlayFocusNode = FocusNode(
    debugLabel: 'MainPageOverlay',
  );
  late final MikazsukiMusicHandler _audio;
  ModalRoute<dynamic>? _route;
  KeyEvent? _handledEscapeEvent;

  bool get _canCheck {
    if (!mounted ||
        !_online ||
        !NeteaseApiService().hasCookie ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return false;
    }
    final room = ref.read(listenTogetherProvider);
    return !room.busy && !room.inRoom;
  }

  void _inviteEvent() => _monitor.update(_canCheck);

  Future<bool> _checkInvites() async {
    if (!_canCheck) return true;
    final api = NeteaseApiService();
    final revision = api.sessionRevision.value;
    final items = await api.checkListenInbox();
    if (items == null) return false;
    final uid = api.currentUser?.userId;
    if (uid == null || !mounted || revision != api.sessionRevision.value) {
      return true;
    }
    await _showInvite(uid, items, revision);
    return true;
  }

  Future<void> _showInvite(
    int uid,
    List<IncomingListenInvite> items,
    int revision,
  ) async {
    final api = NeteaseApiService();
    bool available() =>
        _canCheck &&
        api.sessionRevision.value == revision &&
        api.currentUser?.userId == uid;
    if (!mounted || !available()) return;
    final inv = _alerts.next(uid, items, DateTime.now());
    if (inv == null) return;
    final nav = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(
          Icons.headphones_rounded,
          size: 44,
          color: Theme.of(ctx).colorScheme.primary,
        ),
        title: Text(inv.multi ? '多人一起听邀请' : '双人一起听邀请'),
        content: Text(
          '${inv.inviterName} 邀请你一起听歌',
          textAlign: TextAlign.center,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('稍后再说'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('立即加入'),
          ),
        ],
      ),
    );
    final expiry = Timer(const Duration(seconds: 45), () {
      if (nav.mounted && route.isActive) nav.removeRoute(route);
    });
    final accepted = await nav.push(route);
    expiry.cancel();
    if (accepted != true || !available()) return;
    await ref
        .read(listenTogetherProvider.notifier)
        .joinFromAnyInvite(
          TogetherInvite(
            inv.roomId,
            inv.inviterId,
            multi: inv.multi,
          ).url.toString(),
        );
    if (!mounted || api.currentUser?.userId != uid) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ref.read(listenTogetherProvider).statusText)),
    );
  }

  @override
  void initState() {
    super.initState();
    _audio = ref.read(playerAudioProvider);
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    NeteaseApiService().sessionRevision.addListener(_inviteEvent);
    WidgetsBinding.instance.addPostFrameCallback((_) => _inviteEvent());
    ref.listenManual(
      listenTogetherProvider.select((s) => s.busy || s.inRoom),
      (_, _) => _inviteEvent(),
    );
    ref.listenManual(
      listenTogetherProvider.select((s) => s.notice),
      (prev, next) {
        if (!mounted || next == null || next.id == prev?.id) return;
        showMd3eGlassToast(
          context,
          next.message,
          icon: next.isError
              ? Icons.error_outline_rounded
              : Icons.queue_music_rounded,
        );
      },
    );
    _network = Connectivity().onConnectivityChanged.listen((values) {
      final online = values.any((v) => v != ConnectivityResult.none);
      if (_online == online) return;
      _online = online;
      _inviteEvent();
    }, onError: (Object _) {});
    if (desktopPlayer) {
      playerKeys.onAction = _action;
      playerKeys.onStop = () => _audio.stop();
      playerKeys.refresh();
      if (traySupported) {
        trayChannel.setMethodCallHandler((call) async {
          if (!mounted) return;
          if (call.method == TrayChannel.requestMenu) {
            await _trayMenu();
          } else if (call.method == TrayChannel.onAction &&
              call.arguments is String) {
            await _handleTrayAction(call.arguments as String);
          }
        });
        if (Platform.isLinux) {
          final handler = _audio;
          _trayMediaSub = handler.mediaItem.listen((_) => _syncLinuxTrayMenu());
          _trayStateSub = handler.playbackState.listen(
            (_) => _syncLinuxTrayMenu(),
          );
          trayEnabled.addListener(_syncLinuxTrayMenu);
          DesktopLyricsService().supportChanged.addListener(_syncLinuxTrayMenu);
        }
        configureTray().then((_) => _syncLinuxTrayMenu(force: true));
      }
    }
    _errorSub = _audio.errorStream.listen((msg) {
      if (!mounted) return;
      showMd3eGlassToast(
        context,
        msg,
        icon: Icons.error_outline_rounded,
        duration: const Duration(seconds: 3),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        checkForUpdateSilentlyOnStartup(context);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _inviteEvent();
    } else {
      _monitor.update(false);
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_audio.flushPlaybackSession());
    }
    if (state == AppLifecycleState.detached) {
      unawaited(_audio.flushScrobbleBeforeExit());
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    final handler = _audio;
    try {
      await Future.wait([
        DesktopLyricsService().flushPosition(),
        handler.flushPlaybackSession(),
        handler.flushScrobbleBeforeExit(),
      ]).timeout(const Duration(seconds: 2));
    } catch (_) {}
    if (Platform.isWindows) await WindowsPreferences.flush();
    return AppExitResponse.exit;
  }

  @override
  void dispose() {
    NeteaseApiService().sessionRevision.removeListener(_inviteEvent);
    _network?.cancel();
    _monitor.update(false);
    unawaited(_audio.flushScrobbleBeforeExit());
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _overlayFocusNode.dispose();
    _shellFocusScope.dispose();
    if (traySupported) trayChannel.setMethodCallHandler(null);
    if (Platform.isLinux) {
      trayEnabled.removeListener(_syncLinuxTrayMenu);
      DesktopLyricsService().supportChanged.removeListener(_syncLinuxTrayMenu);
    }
    _trayMediaSub?.cancel();
    _trayStateSub?.cancel();
    playerKeys.onAction = null;
    playerKeys.onStop = null;
    _errorSub?.cancel();
    super.dispose();
  }

  bool full = false, mini = false, changing = false, wasMaximized = false;
  Rect? saved;
  Future<void> _mode(PlayerAction action) async {
    if (changing) return;
    changing = true;
    try {
      final wantFull = action == PlayerAction.screen && !full;
      final wantMini = action == PlayerAction.mini && !mini;
      if (full) await windowManager.setFullScreen(false);
      if (mini) {
        await windowManager.setBounds(saved!);
        await windowManager.setMinimumSize(const Size(860, 600));
        if (wasMaximized) await windowManager.maximize();
      }
      if (wantMini) {
        wasMaximized = await windowManager.isMaximized();
        if (wasMaximized) await windowManager.unmaximize();
        saved = await windowManager.getBounds();
        await windowManager.setMinimumSize(const Size(360, 122));
        if (mounted) {
          setState(() {
            mini = true;
            full = false;
          });
        }
        await windowManager.setSize(const Size(460, 130));
      } else {
        if (wantFull) {
          await windowManager.setFullScreen(true);
          if (Platform.isWindows) {
            await windowManager.focus();
          }
        }
        if (mounted) {
          setState(() {
            mini = false;
            full = wantFull;
          });
        }
      }
    } finally {
      changing = false;
      _syncLinuxTrayMenu();
      if (mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (full || mini) {
            _overlayFocusNode.requestFocus();
          } else {
            _shellFocusScope.requestFocus();
          }
        });
      }
    }
  }

  List<(String, String)> _buildTrayMenuItems({required bool forLinux}) {
    final handler = _audio;
    final song = handler.mediaItem.value;
    final state = handler.playbackState.value;
    final liked =
        song != null && ref.read(likedSongsProvider).contains(song.id);
    final loop = handler.diceEnabled
        ? '骰子模式'
        : state.shuffleMode == AudioServiceShuffleMode.all
        ? '随机播放'
        : state.repeatMode == AudioServiceRepeatMode.one
        ? '单曲循环'
        : '列表循环';
    final rawTitle = song == null
        ? appDisplayName
        : [song.title, song.artist].whereType<String>().join(' · ');
    final cleanTitle = rawTitle.replaceAll(RegExp(r'[\r\n\t]'), ' ');
    final title = forLinux ? cleanTitle : cleanTitle.replaceAll('&', '&&');
    return <(String, String)>[
      (title, ''),
      ('', ''),
      if (forLinux) ('显示主窗口', 'show'),
      if (forLinux) ('', ''),
      ('上一首', 'previous'),
      (state.playing ? '暂停' : '播放', 'play'),
      ('下一首', 'next'),
      (liked ? '取消喜欢' : '喜欢歌曲', 'like'),
      ('', ''),
      ('$loop · 切换模式', 'loop'),
      (mini ? '完整模式' : '迷你模式', 'mini'),
      (full ? '退出全屏' : '全屏播放', 'screen'),
      if (!forLinux || DesktopLyricsService().isSupported)
        (
          ref.read(appearanceProvider).desktopLyricsEnabled
              ? '关闭桌面歌词'
              : '打开桌面歌词',
          'lyrics',
        ),
      ('', ''),
      ('设置', 'settings'),
      ('退出', 'quit'),
    ];
  }

  void _syncLinuxTrayMenu({bool force = false}) {
    if (!mounted || !Platform.isLinux || !trayEnabled.value) return;
    final items = _buildTrayMenuItems(forLinux: true);
    final signature = items.map((e) => '${e.$1}|${e.$2}').join('\n');
    if (!force && signature == _lastLinuxTraySignature) return;
    _lastLinuxTraySignature = signature;
    unawaited(updateLinuxTrayMenu(items));
  }

  Future<void> _trayMenu() async {
    final items = _buildTrayMenuItems(forLinux: false);
    final index = await showWindowsTrayMenu(
      items.map((item) => item.$1).toList(),
    );
    if (!mounted || index == null || index < 0 || index >= items.length) return;
    await _handleTrayAction(items[index].$2);
  }

  Future<void> _handleTrayAction(String key) async {
    final handler = _audio;
    if (key == TrayChannel.actionRestored) {
      SchedulerBinding.instance.scheduleForcedFrame();
      if (mounted) setState(() {});
      return;
    }
    if (key == TrayChannel.actionQuit) {
      await Future.wait([
        DesktopLyricsService().flushPosition(),
        handler.flushPlaybackSession(),
        handler.flushScrobbleBeforeExit(),
      ]).timeout(const Duration(seconds: 2), onTimeout: () => const []);
      if (Platform.isWindows) await WindowsPreferences.flush();
      await quitTray();
    } else if (key == 'loop') {
      await handler.changeLoopMode();
      _syncLinuxTrayMenu();
    } else if (key == 'settings' || key == 'mini' || key == 'screen') {
      await windowManager.show();
      await windowManager.focus();
      if (!mounted) return;
      if (key == 'settings') {
        if (mini || full) {
          await _mode(mini ? PlayerAction.mini : PlayerAction.screen);
        }
        if (mounted) context.go(AppRouter.setting);
      } else {
        _action(PlayerAction.values.byName(key));
      }
    } else if (key.isNotEmpty) {
      _action(PlayerAction.values.byName(key));
      _syncLinuxTrayMenu();
    }
  }

  void _action(PlayerAction action) {
    final h = _audio;
    final appearance = ref.read(appearanceProvider);
    final settings = ref.read(appearanceProvider.notifier);
    switch (action) {
      case PlayerAction.play:
        h.toggle();
      case PlayerAction.previous:
        h.skipToPrevious();
      case PlayerAction.next:
        h.skipToNext();
      case PlayerAction.louder:
        h.setVolume(h.currentVolume + 10);
      case PlayerAction.softer:
        h.setVolume(h.currentVolume - 10);
      case PlayerAction.mini:
      case PlayerAction.screen:
        if (desktopPlayer) {
          _mode(action);
        } else if (ref.read(currentRouterPathProvider) == AppRouter.play) {
          if (context.canPop()) context.pop();
        } else {
          context.push(AppRouter.play);
        }
      case PlayerAction.like:
        final song = h.mediaItem.value;
        if (song != null && !song.id.startsWith('file:')) {
          ref.read(likedSongsProvider.notifier).toggleLike(song.id);
        }
      case PlayerAction.lyrics:
        if (DesktopLyricsService().isSupported) {
          settings.setDesktopLyricsEnabled(!appearance.desktopLyricsEnabled);
        }
      case PlayerAction.translate:
        settings.setShowLyricTranslation(!appearance.showLyricTranslation);
    }
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (!mounted || playerKeys.recording) return false;
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.escape &&
        event.physicalKey != PhysicalKeyboardKey.escape) {
      return false;
    }
    if (!full && !mini) return false;
    // Allow dialogs, bottom sheets, popup menus, or root routes above MainPage
    // to consume Escape first before exiting fullscreen / mini mode.
    if (_route?.isCurrent != true) return false;
    // Dismiss any hovered tooltip (e.g. "退出全屏 (Esc)") so Flutter's
    // RawTooltip early key handler never swallows Escape before fullscreen
    // exits, and record the event so _key does not toggle twice.
    _handledEscapeEvent = event;
    Tooltip.dismissAllToolTips();
    _action(full ? PlayerAction.screen : PlayerAction.mini);
    return true;
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (playerKeys.recording || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    if (identical(event, _handledEscapeEvent)) {
      return KeyEventResult.handled;
    }
    if ((event.logicalKey == LogicalKeyboardKey.escape ||
            event.physicalKey == PhysicalKeyboardKey.escape) &&
        (full || mini)) {
      if (event is KeyDownEvent) {
        Tooltip.dismissAllToolTips();
        _action(full ? PlayerAction.screen : PlayerAction.mini);
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        ref.read(currentRouterPathProvider) == AppRouter.play) {
      if (event is KeyDownEvent) {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(AppRouter.home);
        }
      }
      return KeyEventResult.handled;
    }
    if (FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditableText>() !=
        null) {
      return KeyEventResult.ignored;
    }
    if (!playerKeys.localEnabled) return KeyEventResult.ignored;
    final chord = currentChord(event);
    if (chord == null) return KeyEventResult.ignored;
    for (final a in PlayerAction.values) {
      if (playerKeys.value(a, false) != chord) continue;
      if (event is KeyDownEvent ||
          a == PlayerAction.louder ||
          a == PlayerAction.softer) {
        _action(a);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (Platform.isLinux) {
      ref.listen(
        appearanceProvider.select((a) => a.desktopLyricsEnabled),
        (_, _) => _syncLinuxTrayMenu(),
      );
      ref.listen(likedSongsProvider, (_, _) => _syncLinuxTrayMenu());
    }
    final size = MediaQuery.sizeOf(context);
    final isDesktop = size.width >= 760 && size.height >= 540;
    if (!desktopPlayer) {
      return FocusScope(
        node: _shellFocusScope,
        autofocus: true,
        onKeyEvent: _key,
        child:
            isDesktop && ref.watch(currentRouterPathProvider) != AppRouter.play
            ? DesktopExpressiveShell(child: widget.child)
            : _MobileExpressiveShell(child: widget.child),
      );
    }
    return FocusScope(
      node: _shellFocusScope,
      autofocus: true,
      onKeyEvent: _key,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: mini || full,
            child: Offstage(
              offstage: mini || full,
              child: TickerMode(
                enabled: !mini && !full,
                child: OverflowBox(
                  minWidth: mini ? saved!.width : size.width,
                  maxWidth: mini ? saved!.width : size.width,
                  minHeight: mini ? saved!.height : size.height,
                  maxHeight: mini ? saved!.height : size.height,
                  child: MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(size: mini ? saved!.size : size),
                    child: DesktopExpressiveShell(child: widget.child),
                  ),
                ),
              ),
            ),
          ),
          if (full)
            Focus(
              focusNode: _overlayFocusNode,
              autofocus: true,
              child: const DesktopPlayPage(immersive: true),
            ),
          if (mini)
            Focus(
              focusNode: _overlayFocusNode,
              autofocus: true,
              child: WindowHeader(
                mini: true,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const _MiniPlayer(),
                    if (Platform.isWindows)
                      const Positioned(top: 0, right: 4, child: WindowButtons(mini: true)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class DesktopExpressiveShell extends ConsumerStatefulWidget {
  final Widget child;

  const DesktopExpressiveShell({super.key, required this.child});

  @override
  ConsumerState<DesktopExpressiveShell> createState() =>
      _DesktopExpressiveShellState();
}

class _DesktopExpressiveShellState
    extends ConsumerState<DesktopExpressiveShell> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  int _selectedIndex(String path) {
    if (path == AppRouter.search) return 1;
    if (path == AppRouter.together) return 2;
    if (path == AppRouter.user) return 3;
    if (path == AppRouter.setting) return 4;
    return 0;
  }

  void _onNavTap(int index) {
    switch (index) {
      case 0:
        context.go(AppRouter.home);
        break;
      case 1:
        context.go(AppRouter.search);
        break;
      case 2:
        context.go(AppRouter.together);
        break;
      case 3:
        context.go(AppRouter.user);
        break;
      case 4:
        context.go(AppRouter.setting);
        break;
    }
  }

  void _showQuickThemePicker(BuildContext context) {
    final appearance = ref.read(appearanceProvider);
    final notifier = ref.read(appearanceProvider.notifier);
    showDialog<void>(
      context: context,
      builder: (ctx) => Consumer(
        builder: (ctx, dialogRef, _) {
          final current = dialogRef.watch(appearanceProvider);
          final cs = Theme.of(ctx).colorScheme;
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
            scrollable: true,
            title: const Text(
              '快捷外观切换',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '主题色',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: kThemeColorPresets.map((preset) {
                      final selected = showsManualPalette(ctx, current) &&
                          current.colorPresetId == preset.id;
                      return MotionPressScale(
                        pressedScale: 0.90,
                        scene: MotionScene.buttonFeedback,
                        child: Tooltip(
                          message: preset.name,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: preset.color,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected
                                    ? cs.onSurface
                                    : Colors.transparent,
                                width: 2.5,
                              ),
                            ),
                            child: Material(
                              color: Colors.transparent,
                              shape: const CircleBorder(),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => notifier.setColorPreset(preset.id),
                                child: selected
                                    ? Icon(
                                        Icons.check_rounded,
                                        color: contrastingInk(preset.color),
                                        size: 18,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const CustomThemeButton(),
                  const SizedBox(height: 16),
                  Text(
                    '色彩风格',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: ColorSchemeStyle.values.map((s) {
                      return ChoiceChip(
                        label: Text(s.label),
                        selected: current.schemeStyle == s,
                        shape: const StadiumBorder(),
                        onSelected: (_) => notifier.setSchemeStyle(s),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '界面样式',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: UiStylePreset.values.map((s) {
                      return ChoiceChip(
                        label: Text(s.label),
                        selected: current.uiStyle == s,
                        shape: const StadiumBorder(),
                        onSelected: (_) => notifier.setUiStyle(s),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('跟随专辑封面动态取色'),
                    value: current.followCoverColor,
                    onChanged: (v) => notifier.setFollowCoverColor(v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  context.go(AppRouter.setting);
                },
                child: const Text('更多设置'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('完成'),
              ),
            ],
          );
        },
      ),
    );
    // Keep analyzer happy on unused local if needed
    assert(appearance.colorPresetId.isNotEmpty);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final appleNowPlaying = ref.watch(
      appearanceProvider.select((a) => a.appleNowPlaying),
    );
    final togetherInRoom = ref.watch(
      listenTogetherProvider.select((s) => s.inRoom),
    );
    final watchedPath = ref.watch(currentRouterPathProvider);
    final currentPath =
        GoRouter.maybeOf(context)?.state.uri.path ?? watchedPath;
    // Keep the same Navigator when switching player styles.
    final immersivePage =
        desktopPlayer && currentPath == AppRouter.play && appleNowPlaying;
    final selectedIdx = _selectedIndex(currentPath);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final skinTheme = AppSkinTheme.of(context);

    final motion = MotionTheme.of(context);
    final chromeDuration = motion.duration(
      const Duration(milliseconds: 340),
      allowZeroWhenReduced: true,
    );
    final chromeSpring = motion.spring(MotionScene.playerExpand);

    return Focus(
      autofocus: true,
      child: Scaffold(
        backgroundColor: skinTheme.hasBackgroundImage
            ? Colors.transparent
            : cs.surface,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Full-window content host: every normal page AND Navigator.push
            // subpage (Cloud Drive, OBS Overlay, Local Music, Artist/Album)
            // stays cleanly clear of the top bar and left floating glass rail,
            // while Apple Music immersive play stage expands to 100% edge-to-edge.
            Positioned.fill(
              child: immersivePage
                  ? widget.child
                  : Builder(
                      builder: (context) {
                        final mq = MediaQuery.of(context);
                        final bottomClearance = math.max(
                          mq.padding.bottom,
                          96.0,
                        );
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(96, 66, 12, 12),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(24),
                            child: DecoratedBox(
                              position: DecorationPosition.foreground,
                              decoration: currentPath == AppRouter.play
                                  ? BoxDecoration(
                                      borderRadius: BorderRadius.circular(24),
                                      border: Border.all(
                                        color: Colors.white.withAlpha(24),
                                        width: 1,
                                      ),
                                    )
                                  : const BoxDecoration(),
                              child: MediaQuery(
                                data: mq.copyWith(
                                  padding: mq.padding.copyWith(
                                    bottom: bottomClearance,
                                  ),
                                ),
                                child: widget.child,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),

            // Top Window Bar (glides smoothly up and unmounts during immersive play stage)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedSwitcher(
                duration: chromeDuration,
                switchInCurve: chromeSpring,
                switchOutCurve: MotionCurves.effectsFast,
                transitionBuilder: (child, anim) => AnimatedBuilder(
                  animation: anim,
                  child: child,
                  builder: (_, c) => Opacity(
                    opacity: anim.value.clamp(0.0, 1.0),
                    child: FractionalTranslation(
                      translation: Offset(0, -0.6 * (1.0 - anim.value)),
                      child: c,
                    ),
                  ),
                ),
                child: immersivePage
                    ? const SizedBox.shrink(key: ValueKey('top-hidden'))
                    : WindowHeader(
                        key: const ValueKey('top-visible'),
                        enabled: true,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                          child: SizedBox(
                            height: 44,
                            child: Row(
                              children: [
                              GestureDetector(
                                onTap: () => context.go(AppRouter.home),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: Image.asset(
                                        AppImages.logo,
                                        width: 34,
                                        height: 34,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      appDisplayName,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.2,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 24),
                              if (currentPath != AppRouter.search)
                                Expanded(
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 460,
                                      ),
                                      child: SearchBarWithSuggestions(
                                        controller: _searchController,
                                        onSubmit: (q) => context.go(
                                          AppRouter.search,
                                          extra: q,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              else
                                const Spacer(),
                              const SizedBox(width: 12),
                              if (desktopPlayer) ...[
                                Md3eGlassIconButton(
                                  tooltip: '迷你模式',
                                  size: 36,
                                  iconSize: 18,
                                  onPressed: () => playerKeys.onAction?.call(
                                    PlayerAction.mini,
                                  ),
                                  icon: Icons.picture_in_picture_alt_rounded,
                                ),
                                const SizedBox(width: 8),
                                Md3eGlassIconButton(
                                  tooltip: '全屏播放器',
                                  size: 36,
                                  iconSize: 19,
                                  onPressed: () => playerKeys.onAction?.call(
                                    PlayerAction.screen,
                                  ),
                                  icon: Icons.fullscreen_rounded,
                                ),
                                const SizedBox(width: 8),
                              ],
                              Md3eGlassIconButton(
                                tooltip: '外观颜色与样式',
                                size: 36,
                                iconSize: 19,
                                onPressed: () => _showQuickThemePicker(context),
                                icon: Icons.palette_outlined,
                              ),
                              const SizedBox(width: 8),
                              Md3eGlassIconButton(
                                tooltip: isDark ? '切换浅色模式' : '切换深色模式',
                                size: 36,
                                iconSize: 19,
                                onPressed: () => ref
                                    .read(appearanceProvider.notifier)
                                    .toggleDarkLight(
                                      Theme.of(context).brightness,
                                    ),
                                icon: isDark
                                    ? Icons.light_mode_rounded
                                    : Icons.dark_mode_rounded,
                              ),
                              if (Platform.isWindows) const WindowButtons(),
                              ],
                            ),
                          ),
                        ),
                      ),
              ),
            ),

            // Left Floating Liquid-Glass Navigation Capsule
            Positioned(
              left: 14,
              top: 72,
              bottom: 16,
              width: 72,
              child: AnimatedSwitcher(
                duration: chromeDuration,
                switchInCurve: chromeSpring,
                switchOutCurve: MotionCurves.effectsFast,
                transitionBuilder: (child, anim) => AnimatedBuilder(
                  animation: anim,
                  child: child,
                  builder: (_, c) => Opacity(
                    opacity: anim.value.clamp(0.0, 1.0),
                    child: FractionalTranslation(
                      translation: Offset(-0.9 * (1.0 - anim.value), 0),
                      child: c,
                    ),
                  ),
                ),
                child: immersivePage
                    ? const SizedBox.shrink(key: ValueKey('rail-hidden'))
                    : Md3eDesktopGlassRail(
                        key: const ValueKey('rail-visible'),
                        selectedIndex: selectedIdx,
                        onSelected: _onNavTap,
                        items: [
                          const Md3eToolbarItem(
                            icon: Icons.home_outlined,
                            selectedIcon: Icons.home_rounded,
                            label: '发现',
                          ),
                          const Md3eToolbarItem(
                            icon: Icons.search_rounded,
                            selectedIcon: Icons.search_rounded,
                            label: '搜索',
                          ),
                          Md3eToolbarItem(
                            icon: Icons.podcasts_outlined,
                            selectedIcon: Icons.podcasts_rounded,
                            label: '一起听',
                            showBadge: togetherInRoom,
                          ),
                          const Md3eToolbarItem(
                            icon: Icons.library_music_outlined,
                            selectedIcon: Icons.library_music_rounded,
                            label: '音乐库',
                          ),
                          const Md3eToolbarItem(
                            icon: Icons.settings_outlined,
                            selectedIcon: Icons.settings_rounded,
                            label: '设置',
                          ),
                        ],
                      ),
              ),
            ),

            // Bottom Floating Liquid-Glass Desktop Player Bar
            Positioned(
              left: 100,
              right: 16,
              bottom: 14,
              child: AnimatedSwitcher(
                duration: chromeDuration,
                switchInCurve: chromeSpring,
                switchOutCurve: MotionCurves.effectsFast,
                transitionBuilder: (child, anim) => AnimatedBuilder(
                  animation: anim,
                  child: child,
                  builder: (_, c) => Opacity(
                    opacity: anim.value.clamp(0.0, 1.0),
                    child: FractionalTranslation(
                      translation: Offset(0, 0.9 * (1.0 - anim.value)),
                      child: c,
                    ),
                  ),
                ),
                child: immersivePage
                    ? const SizedBox.shrink(key: ValueKey('bar-hidden'))
                    : const _ExpressiveDesktopPlayerBar(
                        key: ValueKey('bar-visible'),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpressiveDesktopPlayerBar extends ConsumerWidget {
  const _ExpressiveDesktopPlayerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final appearance = ref.watch(appearanceProvider);
    final media = ref.watch(mediaItemProvider).value;
    final handler = ref.watch(playerAudioProvider);
    final playback = ref.watch(
      playbackStateProvider.select(
        (s) => (
          playing: s.value?.playing ?? false,
          repeatMode: s.value?.repeatMode ?? AudioServiceRepeatMode.all,
          shuffleMode: s.value?.shuffleMode ?? AudioServiceShuffleMode.none,
          dice: handler.diceEnabled,
        ),
      ),
    );
    final isPlaying = playback.playing;
    final repeatMode = playback.repeatMode;
    final isShuffle = playback.shuffleMode == AudioServiceShuffleMode.all;
    final width = MediaQuery.sizeOf(context).width;
    final compactWidth = width < 980;

    return Md3eLiquidGlass(
      borderRadius: BorderRadius.circular(
        appearance.uiStyle.cardRadius.clamp(22.0, 30.0),
      ),
      blurSigma: 28,
      opacity: 0.52,
      child: Material(
        color: Colors.transparent,
        child: Container(
          height: 84,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
        children: [
          // Track Info
          SizedBox(
            width: compactWidth ? 185 : 230,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                if (ref.read(currentRouterPathProvider) == AppRouter.play &&
                    context.canPop()) {
                  context.pop();
                  return;
                }
                context.push(AppRouter.play);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                child: Row(
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      child: CachedImage(
                        key: ValueKey(media?.id ?? 'empty'),
                        imageUrl: media?.artUri?.toString() ?? '',
                        width: 50,
                        height: 50,
                        borderRadius: 14,
                        pWidth: 160,
                        pHeight: 160,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            media?.title ?? '未在播放',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: media == null || media.id.startsWith('file:')
                                ? null
                                : () => openArtist(context, media),
                            child: Text(
                              media?.artist ?? '点击任意歌曲开始播放',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Center Transport + Seek Bar
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: handler.diceEnabled
                          ? '骰子模式'
                          : isShuffle
                          ? '随机播放'
                          : (repeatMode == AudioServiceRepeatMode.one
                                ? '单曲循环'
                                : '列表循环'),
                      onPressed: () => handler.changeLoopMode(),
                      icon: Icon(
                        handler.diceEnabled
                            ? Icons.casino_rounded
                            : isShuffle
                            ? Icons.shuffle_rounded
                            : (repeatMode == AudioServiceRepeatMode.one
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded),
                        size: 19,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '上一首',
                      onPressed: () => handler.skipToPrevious(),
                      icon: const Icon(Icons.skip_previous_rounded, size: 22),
                    ),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: isPlaying ? '暂停' : '播放',
                      child: MotionPressScale(
                        pressedScale: 0.90,
                        child: MotionContainer(
                          scene: MotionScene.buttonFeedback,
                          width: 48,
                          height: 38,
                          decoration: BoxDecoration(
                            color: cs.safePrimaryFill,
                            borderRadius: BorderRadius.circular(
                              isPlaying ? 12 : 999,
                            ),
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(
                                isPlaying ? 12 : 999,
                              ),
                              onTap: () => handler.toggle(),
                              child: Center(
                                child: AnimatedSwitcher(
                                  duration: MotionTheme.of(context).effectsFast,
                                  transitionBuilder: (child, anim) =>
                                      ScaleTransition(
                                        scale: anim,
                                        child: FadeTransition(
                                          opacity: anim,
                                          child: child,
                                        ),
                                      ),
                                  child: Icon(
                                    isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    key: ValueKey(isPlaying),
                                    color: contrastingInk(cs.safePrimaryFill),
                                    size: 24,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '下一首',
                      onPressed: () => handler.skipToNext(),
                      icon: const Icon(Icons.skip_next_rounded, size: 22),
                    ),
                  ],
                ),
                PlaybackSeekBar(
                  key: ValueKey(media?.id),
                  handler: handler,
                  fallback: media?.duration ?? Duration.zero,
                  intensity: .18,
                  compact: true,
                ),
              ],
            ),
          ),

          const SizedBox(width: 8),

          // Right Tools: Like + Quality + Desktop Lyrics + Queue + Volume
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (media != null && !media.id.startsWith('file:'))
                Builder(
                  builder: (context) {
                    final liked = ref
                        .watch(likedSongsProvider)
                        .contains(media.id);
                    return IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: liked ? '取消喜欢' : '喜欢这首歌',
                      onPressed: () async {
                        final ok = await ref
                            .read(likedSongsProvider.notifier)
                            .toggleLike(media.id);
                        if (!ok && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('请先登录网易云账号以同步红心喜欢'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
                      icon: MotionFavoriteScale(
                        isLiked: liked,
                        child: Icon(
                          liked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 19,
                          color: liked ? Colors.redAccent : cs.onSurfaceVariant,
                        ),
                      ),
                    );
                  },
                ),
              ValueListenableBuilder<String>(
                valueListenable: NeteaseApiService().audioLevelNotifier,
                builder: (context, configuredLevel, _) =>
                    StreamBuilder<SongPlayInfo?>(
                      stream: handler.playInfoStream,
                      initialData: handler.currentPlayInfo,
                      builder: (context, snap) {
                        if (media?.id.startsWith('file:') == true) {
                          return const Text('本地');
                        }
                        final level = snap.data?.level.isNotEmpty == true
                            ? snap.data!.level
                            : configuredLevel;
                        return OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            minimumSize: const Size(0, 30),
                            side: BorderSide(color: cs.outlineVariant),
                          ),
                          onPressed: () => showAudioQualitySheet(context),
                          child: Text(
                            audioQualityShortLabel(level),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        );
                      },
                    ),
              ),
              const SizedBox(width: 4),
              if (desktopPlayer && DesktopLyricsService().showSettingsOption) ...[
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: !DesktopLyricsService().isSupported
                      ? '桌面歌词（当前桌面环境不可用）'
                      : appearance.desktopLyricsEnabled
                      ? '桌面歌词（已开启，点击设置）'
                      : '开启桌面歌词',
                  onPressed: () => showDesktopLyricsSheet(context),
                  icon: Text(
                    '词',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: DesktopLyricsService().isSupported &&
                              appearance.desktopLyricsEnabled
                          ? cs.primary
                          : cs.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
              ],
              if (!compactWidth && media != null) ...[
                ReloadAudioButton(
                  handler: handler,
                  compact: true,
                  iconSize: 19,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: 2),
              ],
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '播放列表',
                onPressed: () => showPlayQueueSheet(context),
                icon: const Icon(Icons.queue_music_rounded, size: 21),
              ),
              if (!compactWidth)
                SizedBox(
                  width: 122,
                  child: StreamBuilder<double>(
                    stream: handler.volumeStream,
                    initialData: handler.currentVolume,
                    builder: (context, snap) {
                      final vol = (snap.data ?? 80).clamp(0.0, 100.0);
                      return Row(
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: vol == 0 ? '取消静音' : '静音',
                            onPressed: () =>
                                handler.setVolume(vol == 0 ? 80 : 0),
                            icon: Icon(
                              vol == 0
                                  ? Icons.volume_off_rounded
                                  : (vol < 50
                                        ? Icons.volume_down_rounded
                                        : Icons.volume_up_rounded),
                              size: 19,
                            ),
                          ),
                          Expanded(
                            child: Slider(
                              value: vol,
                              min: 0,
                              max: 100,
                              onChanged: (v) => handler.setVolume(v),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
        ),
      ),
    );
  }
}

class _MobileExpressiveShell extends ConsumerWidget {
  final Widget child;

  const _MobileExpressiveShell({required this.child});

  int _selectedIndex(String path) {
    if (path == AppRouter.search) return 1;
    if (path == AppRouter.together) return 2;
    if (path == AppRouter.user) return 3;
    if (path == AppRouter.setting) return 4;
    return 0;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomBarStyle = ref.watch(
      appearanceProvider.select((a) => a.bottomBarStyle),
    );
    final currentPath = ref.watch(currentRouterPathProvider);
    final togetherInRoom = ref.watch(
      listenTogetherProvider.select((s) => s.inRoom),
    );
    final media = ref.watch(mediaItemProvider).value;
    final isPlaying = ref.watch(
      playbackStateProvider.select((s) => s.value?.playing ?? false),
    );
    final isPlayPage = currentPath == AppRouter.play;
    final editing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final handler = ref.watch(playerAudioProvider);
    final isFloatingDock = bottomBarStyle == BottomBarStyle.floating;

    final router = GoRouter.maybeOf(context);
    final canPopDirectly =
        isPlayPage ||
        currentPath == AppRouter.home ||
        (router?.canPop() ?? false);

    return PopScope(
      canPop: canPopDirectly,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && currentPath != AppRouter.home) {
          HapticFeedback.selectionClick();
          context.go(AppRouter.home);
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          systemNavigationBarColor: isPlayPage
              ? cs.surface
              : cs.surfaceContainer,
          systemNavigationBarIconBrightness: isDark
              ? Brightness.light
              : Brightness.dark,
        ),
        child: Scaffold(
          extendBody: isFloatingDock,
          backgroundColor: AppSkinTheme.of(context).hasBackgroundImage
              ? Colors.transparent
              : cs.surface,
          body: isPlayPage
              ? child
              : SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      if (currentPath == AppRouter.home)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.asset(
                                  AppImages.logo,
                                  width: 30,
                                  height: 30,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  appDisplayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ),
                              Md3eGlassIconButton(
                                size: 38,
                                iconSize: 18,
                                tooltip: '搜索',
                                onPressed: () => context.go(AppRouter.search),
                                icon: Icons.search_rounded,
                              ),
                              const SizedBox(width: 8),
                              Md3eGlassIconButton(
                                size: 38,
                                iconSize: 18,
                                tooltip: isDark ? '切换浅色模式' : '切换深色模式',
                                onPressed: () => ref
                                    .read(appearanceProvider.notifier)
                                    .toggleDarkLight(
                                      Theme.of(context).brightness,
                                    ),
                                icon: isDark
                                    ? Icons.light_mode_rounded
                                    : Icons.dark_mode_rounded,
                              ),
                            ],
                          ),
                        ),
                      Expanded(child: RepaintBoundary(child: child)),
                    ],
                  ),
                ),
          bottomNavigationBar: isPlayPage || editing
              ? null
              : Md3eFloatingToolbar(
                  style: bottomBarStyle,
                  selectedIndex: _selectedIndex(currentPath),
                  bottomAccessory: media == null
                      ? null
                      : _MobileMiniPlayerCard(
                          media: media,
                          isPlaying: isPlaying,
                          handler: handler,
                          onExpand: () => context.push(AppRouter.play),
                          onShowQueue: () => showPlayQueueSheet(context),
                        ),
                  onSelected: (idx) {
                    switch (idx) {
                      case 0:
                        context.go(AppRouter.home);
                        break;
                      case 1:
                        context.go(AppRouter.search);
                        break;
                      case 2:
                        context.go(AppRouter.together);
                        break;
                      case 3:
                        context.go(AppRouter.user);
                        break;
                      case 4:
                        context.go(AppRouter.setting);
                        break;
                    }
                  },
                  items: [
                    const Md3eToolbarItem(
                      icon: Icons.home_outlined,
                      selectedIcon: Icons.home_rounded,
                      label: '发现',
                    ),
                    const Md3eToolbarItem(
                      icon: Icons.search_rounded,
                      selectedIcon: Icons.search_rounded,
                      label: '搜索',
                    ),
                    Md3eToolbarItem(
                      icon: Icons.podcasts_outlined,
                      selectedIcon: Icons.podcasts_rounded,
                      label: '一起听',
                      showBadge: togetherInRoom,
                    ),
                    const Md3eToolbarItem(
                      icon: Icons.library_music_outlined,
                      selectedIcon: Icons.library_music_rounded,
                      label: '音乐库',
                    ),
                    const Md3eToolbarItem(
                      icon: Icons.settings_outlined,
                      selectedIcon: Icons.settings_rounded,
                      label: '设置',
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Interactive mobile mini-player card with physical follow-through gestures:
/// - Swipe up on the track bar to expand the full play page.
/// - Swipe left / right on the track bar (away from OS edge-back zones) to
///   skip next / previous with rubber-band tracking and haptic feedback.
/// - Non-interactive artist text so taps never accidentally open artist sheets.
class _MobileMiniPlayerCard extends StatefulWidget {
  final MediaItem media;
  final bool isPlaying;
  final MikazsukiMusicHandler handler;
  final VoidCallback onExpand;
  final VoidCallback onShowQueue;

  const _MobileMiniPlayerCard({
    required this.media,
    required this.isPlaying,
    required this.handler,
    required this.onExpand,
    required this.onShowQueue,
  });

  @override
  State<_MobileMiniPlayerCard> createState() => _MobileMiniPlayerCardState();
}

class _MobileMiniPlayerCardState extends State<_MobileMiniPlayerCard>
    with TickerProviderStateMixin {
  late final MotionController _dxCtrl = MotionController.unbounded(
    vsync: this,
    value: 0.0,
    initialScene: MotionScene.gestureRelease,
    debugLabel: 'MiniPlayerHorizontalSwipe',
  );
  late final MotionController _dyCtrl = MotionController.unbounded(
    vsync: this,
    value: 0.0,
    initialScene: MotionScene.gestureRelease,
    debugLabel: 'MiniPlayerVerticalLift',
  );

  bool _draggingH = false;
  bool _draggingV = false;
  bool _hThresholdCrossed = false;
  bool _vThresholdCrossed = false;

  static const double _hTriggerPx = 36.0;
  static const double _vTriggerPx = -18.0;

  @override
  void dispose() {
    _dxCtrl.dispose();
    _dyCtrl.dispose();
    super.dispose();
  }

  bool _inEdgeBackZone(double globalX) {
    final screenW = MediaQuery.sizeOf(context).width;
    final sys = MediaQuery.systemGestureInsetsOf(context);
    final leftGuard = math.max(sys.left, 18.0);
    final rightGuard = math.max(sys.right, 18.0);
    return globalX <= leftGuard || globalX >= screenW - rightGuard;
  }

  void _onHStart(DragStartDetails details) {
    if (_inEdgeBackZone(details.globalPosition.dx)) return;
    _draggingH = true;
    _hThresholdCrossed = false;
    _dxCtrl.stop();
  }

  void _onHUpdate(DragUpdateDetails details) {
    if (!_draggingH) return;
    final delta = details.primaryDelta ?? 0.0;
    final raw = _dxCtrl.value + delta * 0.65;
    _dxCtrl.value = raw.clamp(-48.0, 48.0);
    final crossed = _dxCtrl.value.abs() >= _hTriggerPx;
    if (crossed != _hThresholdCrossed) {
      _hThresholdCrossed = crossed;
      HapticFeedback.selectionClick();
    }
  }

  void _onHEnd(DragEndDetails details) {
    if (!_draggingH) return;
    _draggingH = false;
    final dx = _dxCtrl.value;
    final vx = details.primaryVelocity ?? 0.0;
    if (dx <= -_hTriggerPx || vx < -260) {
      HapticFeedback.lightImpact();
      widget.handler.skipToNext();
    } else if (dx >= _hTriggerPx || vx > 260) {
      HapticFeedback.lightImpact();
      widget.handler.skipToPrevious();
    }
    _hThresholdCrossed = false;
    final motion = MotionTheme.maybeOf(context);
    if (motion.isReduced || !motion.gesturePhysicsEnabled) {
      _dxCtrl.jumpTo(0.0);
    } else {
      _dxCtrl.animateTo(
        0.0,
        scene: MotionScene.gestureRelease,
        theme: motion,
      );
    }
  }

  void _onHCancel() {
    if (!_draggingH) return;
    _draggingH = false;
    _hThresholdCrossed = false;
    _dxCtrl.animateTo(
      0.0,
      scene: MotionScene.gestureRelease,
      theme: MotionTheme.maybeOf(context),
    );
  }

  void _onVStart(DragStartDetails details) {
    _draggingV = true;
    _vThresholdCrossed = false;
    _dyCtrl.stop();
  }

  void _onVUpdate(DragUpdateDetails details) {
    if (!_draggingV) return;
    final delta = details.primaryDelta ?? 0.0;
    final next = _dyCtrl.value + delta * 0.55;
    // Allow upward lift up to -26px and tiny downward press resistance up to +6px.
    _dyCtrl.value = next.clamp(-26.0, 6.0);
    final crossed = _dyCtrl.value <= _vTriggerPx;
    if (crossed != _vThresholdCrossed) {
      _vThresholdCrossed = crossed;
      HapticFeedback.selectionClick();
    }
  }

  void _onVEnd(DragEndDetails details) {
    if (!_draggingV) return;
    _draggingV = false;
    final dy = _dyCtrl.value;
    final vy = details.primaryVelocity ?? 0.0;
    final shouldExpand = dy <= _vTriggerPx || vy < -240;
    _vThresholdCrossed = false;
    final motion = MotionTheme.maybeOf(context);
    if (motion.isReduced || !motion.gesturePhysicsEnabled) {
      _dyCtrl.jumpTo(0.0);
    } else {
      _dyCtrl.animateTo(
        0.0,
        scene: MotionScene.gestureRelease,
        theme: motion,
      );
    }
    if (shouldExpand) {
      HapticFeedback.lightImpact();
      widget.onExpand();
    }
  }

  void _onVCancel() {
    if (!_draggingV) return;
    _draggingV = false;
    _vThresholdCrossed = false;
    _dyCtrl.animateTo(
      0.0,
      scene: MotionScene.gestureRelease,
      theme: MotionTheme.maybeOf(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final media = widget.media;
    final isPlaying = widget.isPlaying;
    final handler = widget.handler;
    final artistText = (media.artist ?? '').trim();

    return AnimatedBuilder(
      animation: _dyCtrl.animation,
      builder: (context, child) {
        final dy = _dyCtrl.value.clamp(-28.0, 8.0);
        final liftRatio = (-dy / 26.0).clamp(0.0, 1.0);
        final scale = 1.0 + liftRatio * 0.022;
        return Transform.translate(
          offset: Offset(0, dy),
          child: Transform.scale(scale: scale, child: child),
        );
      },
      child: Md3eLiquidGlass(
        borderRadius: BorderRadius.circular(24),
        blurSigma: 20,
        opacity: 0.78,
        tintColor: Color.alphaBlend(
          cs.safePrimaryFill.withAlpha(isPlaying ? 18 : 6),
          cs.surfaceContainerHigh,
        ),
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onVerticalDragStart: _onVStart,
                onVerticalDragUpdate: _onVUpdate,
                onVerticalDragEnd: _onVEnd,
                onVerticalDragCancel: _onVCancel,
                onHorizontalDragStart: _onHStart,
                onHorizontalDragUpdate: _onHUpdate,
                onHorizontalDragEnd: _onHEnd,
                onHorizontalDragCancel: _onHCancel,
                child: ListTile(
                  contentPadding: const EdgeInsets.fromLTRB(12, 2, 8, 0),
                  dense: true,
                  onTap: widget.onExpand,
                  leading: AnimatedBuilder(
                    animation: _dxCtrl.animation,
                    child: CachedImage(
                      imageUrl: media.artUri?.toString() ?? '',
                      width: 42,
                      height: 42,
                      borderRadius: 12,
                      pWidth: 140,
                      pHeight: 140,
                    ),
                    builder: (context, child) => Transform.translate(
                      offset: Offset(_dxCtrl.value * 0.35, 0),
                      child: child,
                    ),
                  ),
                  title: AnimatedBuilder(
                    animation: _dxCtrl.animation,
                    child: Text(
                      media.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    builder: (context, child) => Transform.translate(
                      offset: Offset(_dxCtrl.value * 0.55, 0),
                      child: child,
                    ),
                  ),
                  subtitle: AnimatedBuilder(
                    animation: _dxCtrl.animation,
                    child: Text(
                      artistText.isNotEmpty ? artistText : '未知歌手',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    builder: (context, child) => Transform.translate(
                      offset: Offset(_dxCtrl.value * 0.45, 0),
                      child: child,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton.filled(
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(
                          backgroundColor: cs.safePrimaryFill,
                          foregroundColor: contrastingInk(cs.safePrimaryFill),
                        ),
                        tooltip: isPlaying ? '暂停' : '播放',
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          handler.toggle();
                        },
                        icon: Icon(
                          isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 22,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: '下一首',
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          handler.skipToNext();
                        },
                        icon: const Icon(Icons.skip_next_rounded, size: 22),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: '播放列表',
                        onPressed: widget.onShowQueue,
                        icon: const Icon(Icons.queue_music_rounded, size: 19),
                      ),
                    ],
                  ),
                ),
              ),
              RepaintBoundary(
                child: _MobileMiniPlayerWavyProgress(
                  handler: handler,
                  fallbackDuration: media.duration ?? Duration.zero,
                  isPlaying: isPlaying,
                  color: cs.safePrimaryFill,
                  trackColor: cs.onSurface.withAlpha(36),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniPlayer extends ConsumerWidget {
  const _MiniPlayer();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(mediaItemProvider).value;
    final playing = ref.watch(
      playbackStateProvider.select((s) => s.value?.playing ?? false),
    );
    final h = ref.watch(playerAudioProvider);
    return Material(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              CachedImage(
                imageUrl: song?.artUri?.toString() ?? '',
                width: 48,
                height: 48,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song?.title ?? '未在播放',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      song?.artist ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '上一首',
                onPressed: h.skipToPrevious,
                icon: const Icon(Icons.skip_previous_rounded),
              ),
              IconButton.filled(
                tooltip: '播放 / 暂停',
                onPressed: h.toggle,
                icon: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
              ),
              IconButton(
                tooltip: '下一首',
                onPressed: h.skipToNext,
                icon: const Icon(Icons.skip_next_rounded),
              ),
              IconButton(
                tooltip: '完整模式',
                onPressed: () => playerKeys.onAction?.call(PlayerAction.mini),
                icon: const Icon(Icons.open_in_full_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MobileMiniPlayerWavyProgress extends StatefulWidget {
  final MikazsukiMusicHandler handler;
  final Duration fallbackDuration;
  final bool isPlaying;
  final Color color;
  final Color trackColor;

  const _MobileMiniPlayerWavyProgress({
    required this.handler,
    required this.fallbackDuration,
    required this.isPlaying,
    required this.color,
    required this.trackColor,
  });

  @override
  State<_MobileMiniPlayerWavyProgress> createState() =>
      _MobileMiniPlayerWavyProgressState();
}

class _MobileMiniPlayerWavyProgressState
    extends State<_MobileMiniPlayerWavyProgress> {
  late Stream<Duration> _positionStream;

  @override
  void initState() {
    super.initState();
    _positionStream = widget.handler.positionStream.distinct(
      (a, b) => a.inMilliseconds ~/ 300 == b.inMilliseconds ~/ 300,
    );
  }

  @override
  void didUpdateWidget(covariant _MobileMiniPlayerWavyProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.handler, widget.handler)) {
      _positionStream = widget.handler.positionStream.distinct(
        (a, b) => a.inMilliseconds ~/ 300 == b.inMilliseconds ~/ 300,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: _positionStream,
      initialData: widget.handler.currentPosition,
      builder: (context, posSnap) {
        final pos = posSnap.data ?? Duration.zero;
        final total = widget.handler.currentDuration > Duration.zero
            ? widget.handler.currentDuration
            : widget.fallbackDuration;
        return DockProgressScrubber(
          position: pos,
          duration: total,
          isPlaying: widget.isPlaying,
          color: widget.color,
          trackColor: widget.trackColor,
          onSeek: (target) => widget.handler.seek(target),
        );
      },
    );
  }
}
