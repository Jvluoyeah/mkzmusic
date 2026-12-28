import '../../widgets/storage_card.dart';
import 'dart:io';
import '../../common/android_media_lyrics.dart';
import '../../common/windows_tray.dart';
import '../local_music.dart';
import '../../widgets/sleep_timer.dart';
import 'package:mikazsukis_playlist/common/app_update_service.dart';
import 'package:mikazsukis_playlist/widgets/update_dialog.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/desktop_lyrics_service.dart';
import 'package:mikazsukis_playlist/common/direct_network_service.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/core/motion/motion.dart';
import 'package:mikazsukis_playlist/widgets/color_picker.dart';
import 'package:mikazsukis_playlist/widgets/liquid_glass_control.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';
import 'package:mikazsukis_playlist/pages/home/provider.dart';
import 'package:mikazsukis_playlist/pages/user/provider.dart';
import 'package:mikazsukis_playlist/router/app_router.dart';
import 'package:mikazsukis_playlist/widgets/lyric_color_picker.dart';
import 'package:mikazsukis_playlist/widgets/player_sheets.dart';
import 'package:mikazsukis_playlist/widgets/skin_section.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'player_options.dart';
import 'obs_overlay_page.dart';
import 'package:mikazsukis_playlist/common/obs_overlay_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class SettingPage extends ConsumerStatefulWidget {
  const SettingPage({super.key});

  @override
  ConsumerState<SettingPage> createState() => _SettingPageState();
}

class _SettingPageState extends ConsumerState<SettingPage> {
  late final TextEditingController _apiController;
  late bool _useExternal;
  late String _audioLevel;
  late String _cellularLevel;
  late bool _scrobbleEnabled;
  late bool _directBypassEnabled;
  DirectNetworkStatus? _directNetStatus;
  bool _testing = false;
  String? _statusText;
  bool _statusOk = false;
  DownloadSource? _downloadSource;
  Future<void> _loadDownloadSource() async {
    final choice = await DownloadSource.load();
    if (mounted) setState(() => _downloadSource = choice);
  }

  bool _checkingUpdate = false;
  String? _updateMessage;
  bool _updateHasNew = false;

  void _syncAudioLevel() {
    final latest = NeteaseApiService().audioLevelNotifier.value;
    if (mounted && _audioLevel != latest) {
      setState(() => _audioLevel = latest);
    }
  }

  Future<void> _loadDirectNetworkStatus() async {
    final status = await DirectNetworkService().queryAndroidStatus();
    if (mounted) {
      setState(() {
        _directBypassEnabled = DirectNetworkService().directBypassEnabled;
        _directNetStatus = status;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _loadDownloadSource();
    final api = NeteaseApiService();
    _useExternal = api.useExternalServer;
    _audioLevel = api.audioLevel;
    _cellularLevel = api.cellularLevel;
    _scrobbleEnabled = api.scrobbleEnabled;
    _directBypassEnabled = DirectNetworkService().directBypassEnabled;
    _loadDirectNetworkStatus();
    _apiController = TextEditingController(text: api.baseUrl);
    api.audioLevelNotifier.addListener(_syncAudioLevel);
  }

  @override
  void dispose() {
    NeteaseApiService().audioLevelNotifier.removeListener(_syncAudioLevel);
    _apiController.dispose();
    super.dispose();
  }

  Future<void> _checkUpdate() async {
    setState(() {
      _checkingUpdate = true;
      _updateMessage = null;
    });
    final result = await AppUpdateService().checkForUpdate();
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      if (result.error != null) {
        _updateHasNew = false;
        _updateMessage = result.error;
      } else if (result.hasUpdate && result.latest != null) {
        _updateHasNew = true;
        _updateMessage = '发现新版本 v${result.latest!.version}';
      } else {
        _updateHasNew = false;
        _updateMessage = '当前已是最新版本（v${AppUpdateService.currentVersion}）';
      }
    });
    if (result.hasUpdate && result.latest != null && mounted) {
      await showUpdateDialog(context, result.latest!);
      await _loadDownloadSource();
    }
  }

  Future<void> _openReleasePage() async {
    final opened = await AppUpdateService().openExternalUrl(
      AppUpdateService.releasePageUrl,
    );
    if (!opened) {
      await Clipboard.setData(
        const ClipboardData(text: AppUpdateService.releasePageUrl),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('已复制发布页地址：${AppUpdateService.releasePageUrl}'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _toggleExternal(bool value) async {
    await NeteaseApiService().setUseExternalServer(value);
    if (!mounted) return;
    setState(() {
      _useExternal = value;
      _statusText = null;
    });
    ref.invalidate(newAlbumProvider);
    ref.invalidate(userLibraryProvider);
  }

  Future<void> _pickAudioDevice(BuildContext context) async {
    final handler = MikazsukiMusicHandler();
    final options = handler.audioDeviceOptions;
    final currentName = handler.activeAudioDevice.name.trim().isEmpty
        ? 'auto'
        : handler.activeAudioDevice.name.trim();
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('选择音频输出设备'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final opt in options)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: Icon(
                      opt.name == currentName
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: opt.name == currentName
                          ? Theme.of(ctx).colorScheme.primary
                          : Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                    title: Text(
                      opt.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.pop(ctx, opt.name),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (selected == null || !context.mounted) return;
    final applied = await handler.selectAudioDeviceByName(selected);
    if (!context.mounted) return;
    setState(() {});
    showMd3eGlassToast(context, applied ? '已选择音频输出设备' : '设备不可用，请重新选择');
  }

  Future<void> _saveAndTest() async {
    setState(() {
      _testing = true;
      _statusText = null;
    });
    if (_useExternal) {
      await NeteaseApiService().setBaseUrl(_apiController.text);
    }
    final (ok, msg) = await NeteaseApiService().testConnection();
    if (!mounted) return;
    setState(() {
      _testing = false;
      _statusOk = ok;
      _statusText = msg;
    });
    if (ok) {
      ref.invalidate(newAlbumProvider);
      ref.invalidate(userLibraryProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final appearance = ref.watch(appearanceProvider);
    final appearanceNotifier = ref.read(appearanceProvider.notifier);
    final motionSettings = ref.watch(motionProvider);
    final motionNotifier = ref.read(motionProvider.notifier);
    final metrics = AppLayoutMetrics.of(context);
    final compact = metrics.compact;
    final pageH = metrics.pageHorizontal;
    final cardPad = metrics.cardPadding;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        pageH,
        metrics.pageTop,
        pageH,
        32 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        Text(
          '设置',
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 18),

        const Md3eSectionHeader(
          icon: Icons.tune_rounded,
          title: '播放与交互',
        ),
        const SizedBox(height: 10),
        ValueListenableBuilder<bool>(
          valueListenable: MikazsukiMusicHandler().macOsNativeAudioNotifier,
          builder: (context, useNativeMac, _) {
            final handler = MikazsukiMusicHandler();
            return Md3eSegmentedCardList(
              children: [
                ...buildPlayerOptionTiles(context),
                if (Platform.isAndroid)
                  ValueListenableBuilder<bool>(
                    valueListenable: systemLyricsEnabled,
                    builder: (context, enabled, _) => SwitchListTile(
                      secondary: Md3eIconBadge(
                        icon: Icons.subtitles_rounded,
                        backgroundColor: cs.primaryContainer,
                        foregroundColor: cs.onPrimaryContainer,
                      ),
                      title: const Text('锁屏与流体云歌词'),
                      subtitle: const Text('向系统提供同步歌词，由支持的锁屏和流体云显示'),
                      value: enabled,
                      onChanged: setSystemLyrics,
                    ),
                  ),
                if (traySupported)
                  ValueListenableBuilder<bool>(
                    valueListenable: trayEnabled,
                    builder: (context, enabled, _) => SwitchListTile(
                      secondary: Md3eIconBadge(
                        icon: Icons.dock_rounded,
                        backgroundColor: cs.secondaryContainer,
                        foregroundColor: cs.onSecondaryContainer,
                      ),
                      title: const Text('系统托盘'),
                      subtitle: Text(
                        Platform.isLinux
                            ? '关闭窗口后继续播放，可通过系统托盘菜单恢复或退出（GNOME 桌面需启用 AppIndicator 扩展）'
                            : '关闭窗口后继续播放，左键恢复窗口，右键打开托盘菜单',
                      ),
                      value: enabled,
                      onChanged: (value) async {
                        if (!await configureTray(value) && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('无法添加托盘图标，请重试')),
                          );
                        }
                      },
                    ),
                  ),
                SwitchListTile(
                  secondary: Md3eIconBadge(
                    icon: Icons.history_rounded,
                    backgroundColor: cs.tertiaryContainer,
                    foregroundColor: cs.onTertiaryContainer,
                  ),
                  title: const Text('启动时恢复上次播放'),
                  subtitle: const Text('打开应用时恢复上次关闭前的歌曲和播放列表（保持暂停）'),
                  value: handler.resumeLastSession,
                  onChanged: (enabled) async {
                    await handler.setResumeLastSession(enabled);
                    if (mounted) setState(() {});
                  },
                ),
                SwitchListTile(
                  secondary: Md3eIconBadge(
                    icon: Icons.auto_awesome_rounded,
                    backgroundColor: cs.primaryContainer,
                    foregroundColor: cs.onPrimaryContainer,
                  ),
                  title: const Text('Apple Music 沉浸播放页'),
                  subtitle: const Text('流动封面流体背景、景深虚化歌词与悬浮唱片质感，关闭切换为简洁封面播放视图'),
                  value: appearance.appleNowPlaying,
                  onChanged: (enabled) =>
                      appearanceNotifier.setAppleNowPlaying(enabled),
                ),
                SwitchListTile(
                  secondary: Md3eIconBadge(
                    icon: Icons.people_outline_rounded,
                    backgroundColor: cs.secondaryContainer,
                    foregroundColor: cs.onSecondaryContainer,
                  ),
                  title: const Text('显示热门歌手'),
                  subtitle: const Text('在发现页与搜索页展示热门歌手推荐，默认关闭'),
                  value: appearance.showHotArtists,
                  onChanged: (enabled) =>
                      appearanceNotifier.setShowHotArtists(enabled),
                ),
                SwitchListTile(
                  secondary: Md3eIconBadge(
                    icon: Icons.graphic_eq_rounded,
                    backgroundColor: cs.tertiaryContainer,
                    foregroundColor: cs.onTertiaryContainer,
                  ),
                  title: const Text('音频淡入淡出'),
                  subtitle: const Text('切歌、暂停和恢复播放时平滑调整音量'),
                  value: handler.fadeEnabled,
                  onChanged: (enabled) {
                    handler.setFadeEnabled(enabled);
                    setState(() {});
                  },
                ),
                if (!kIsWeb &&
                    (Platform.isMacOS ||
                        Platform.isWindows ||
                        Platform.isLinux) &&
                    handler.supportsAudioDeviceSelection &&
                    !useNativeMac)
                  StreamBuilder<Object?>(
                    stream: handler.audioDeviceStream,
                    builder: (context, _) => ListTile(
                      leading: Md3eIconBadge(
                        icon: Icons.speaker_rounded,
                        backgroundColor: cs.primaryContainer,
                        foregroundColor: cs.onPrimaryContainer,
                      ),
                      title: const Text('音频输出设备'),
                      subtitle: Text(handler.activeAudioDeviceLabel),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _pickAudioDevice(context),
                    ),
                  ),
                if (!kIsWeb && Platform.isMacOS)
                  SwitchListTile(
                    secondary: Md3eIconBadge(
                      icon: Icons.spatial_audio_off_rounded,
                      backgroundColor: cs.secondaryContainer,
                      foregroundColor: cs.onSecondaryContainer,
                    ),
                    title: const Text('系统原生音频引擎'),
                    subtitle: const Text(
                      '遇到无声或外接声卡、蓝牙耳机兼容问题时，可切换为 macOS 原生播放引擎',
                    ),
                    value: useNativeMac,
                    onChanged: (enabled) async {
                      await handler.setMacOsNativeAudio(enabled);
                      if (!context.mounted) return;
                      showMd3eGlassToast(
                        context,
                        enabled ? '已切换为 macOS 原生播放引擎' : '已切换为标准桌面播放引擎',
                      );
                    },
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 18),

        const Md3eSectionHeader(
          icon: Icons.widgets_rounded,
          title: '媒体与工具',
        ),
        const SizedBox(height: 10),
        Md3eSegmentedCardList(
          children: [
            ListTile(
              leading: Md3eIconBadge(
                icon: Icons.library_music_outlined,
                backgroundColor: cs.primaryContainer,
                foregroundColor: cs.onPrimaryContainer,
              ),
              title: const Text('本地音乐'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const LocalMusic()),
              ),
            ),
            if (ObsOverlayService().isSupported)
              ListTile(
                leading: Md3eIconBadge(
                  icon: Icons.live_tv_rounded,
                  backgroundColor: cs.tertiaryContainer,
                  foregroundColor: cs.onTertiaryContainer,
                ),
                title: const Text('OBS 直播歌词组件'),
                subtitle: const Text('透明背景封面、歌名与双语歌词捕获，支持黑胶唱片等多种样式'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ObsOverlayPage()),
                ),
              ),
            ValueListenableBuilder(
              valueListenable: sleepTimer,
              builder: (context, end, _) => ListTile(
                leading: Md3eIconBadge(
                  icon: Icons.bedtime_outlined,
                  backgroundColor: cs.secondaryContainer,
                  foregroundColor: cs.onSecondaryContainer,
                ),
                title: const Text('睡眠定时器'),
                trailing: Text(
                  end == null
                      ? '未开启'
                      : '${TimeOfDay.fromDateTime(end).format(context)} 暂停',
                ),
                onTap: () => showSleepTimer(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const SkinSection(),
        const SizedBox(height: 14),
        // Appearance: Flat full-width sections (no cramped nested cards)
        const Md3eSectionHeader(
          icon: Icons.palette_rounded,
          title: '外观与配色',
        ),
        const SizedBox(height: 12),
        Md3eTileSelector<ThemeMode>(
          selected: appearance.themeMode,
          segments: const [
            Md3eSegment(
              value: ThemeMode.system,
              icon: Icons.brightness_auto_rounded,
              label: '跟随系统',
            ),
            Md3eSegment(
              value: ThemeMode.light,
              icon: Icons.light_mode_rounded,
              label: '浅色',
            ),
            Md3eSegment(
              value: ThemeMode.dark,
              icon: Icons.dark_mode_rounded,
              label: '深色',
            ),
          ],
          onSelected: appearanceNotifier.setThemeMode,
        ),
        const SizedBox(height: 14),
        Md3eSurfaceCard(
          padding: EdgeInsets.all(compact ? 15 : 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Theme Color Presets
              Text(
                '主题色',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: kThemeColorPresets.map((preset) {
                    final selected = showsManualPalette(context, appearance) &&
                        appearance.colorPresetId == preset.id;
                    return MotionPressScale(
                      pressedScale: 0.94,
                      scene: MotionScene.buttonFeedback,
                      child: Material(
                        animationDuration: const Duration(milliseconds: 180),
                        color: selected
                            ? preset.color.withAlpha(45)
                            : cs.surfaceContainerHigh,
                        shape: StadiumBorder(
                          side: BorderSide(
                            color: selected
                                ? preset.color
                                : cs.outlineVariant.withAlpha(90),
                            width: selected ? 1.8 : 1,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () =>
                              appearanceNotifier.setColorPreset(preset.id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 18,
                                  height: 18,
                                  decoration: BoxDecoration(
                                    color: preset.color,
                                    shape: BoxShape.circle,
                                  ),
                                  child: selected
                                      ? Icon(
                                          Icons.check_rounded,
                                          size: 12,
                                          color: contrastingInk(preset.color),
                                        )
                                      : null,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  preset.name,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const CustomThemeButton(),

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    '跟随当前播放封面动态取色',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text('开启后自动提取专辑封面主色作为全站主题色'),
                  value: appearance.followCoverColor,
                  onChanged: (v) => appearanceNotifier.setFollowCoverColor(v),
                ),
                const Divider(height: 20),

                // Color Scheme Style
                Text(
                  '配色风格',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Md3eConnectedButtonGroup<ColorSchemeStyle>(
                  dense: true,
                  expand: true,
                  selected: appearance.schemeStyle,
                  segments: [
                    for (final style in ColorSchemeStyle.values)
                      Md3eSegment(value: style, label: style.label),
                  ],
                  onSelected: appearanceNotifier.setSchemeStyle,
                ),
              ],
            ),
          ),
        const SizedBox(height: 18),

        // UI Layout Style Presets (flat full-width, no outer nested card)
        const Md3eSectionHeader(
          icon: Icons.dashboard_customize_outlined,
          title: '界面卡片样式',
        ),
        const SizedBox(height: 10),
        StylePresetPicker(
          value: appearance.uiStyle,
          onChanged: appearanceNotifier.setUiStyle,
        ),
        const SizedBox(height: 18),

        // Apple-style Liquid Glass Live Preview & Slider Control
        const Md3eSectionHeader(
          icon: Icons.water_drop_outlined,
          title: '液态玻璃',
        ),
        const SizedBox(height: 10),
        Md3eLiquidGlassControl(
          level: appearance.liquidGlassLevel,
          tint: appearance.liquidGlassTint,
          onLevelChanged: appearanceNotifier.setLiquidGlassLevel,
          onTintChanged: (v) =>
              appearanceNotifier.setLiquidGlassTint(v, persist: false),
          onTintChangeEnd: (v) =>
              appearanceNotifier.setLiquidGlassTint(v, persist: true),
        ),
        if (Platform.isAndroid ||
            Platform.isIOS ||
            MediaQuery.sizeOf(context).width < 820) ...[
          const SizedBox(height: 18),
          const Md3eSectionHeader(
            icon: Icons.layers_outlined,
            title: '底栏风格',
          ),
          const SizedBox(height: 10),
          Md3eTileSelector<BottomBarStyle>(
            selected: appearance.bottomBarStyle,
            segments: const [
              Md3eSegment(
                value: BottomBarStyle.floating,
                label: '悬浮',
                icon: Icons.dock_rounded,
              ),
              Md3eSegment(
                value: BottomBarStyle.fixed,
                label: '固定',
                icon: Icons.view_agenda_outlined,
              ),
            ],
            onSelected: appearanceNotifier.setBottomBarStyle,
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              appearance.bottomBarStyle.description,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ),
        ],
        const SizedBox(height: 18),

        // Global Motion & Interaction Settings
        const Md3eSectionHeader(
          icon: Icons.animation_rounded,
          title: '动画与交互',
        ),
        const SizedBox(height: 10),
        Md3eTileSelector<MotionStyle>(
          selected: motionSettings.style,
          segments: const [
            Md3eSegment(
              value: MotionStyle.natural,
              label: '自然（默认）',
              icon: Icons.bolt_rounded,
            ),
            Md3eSegment(
              value: MotionStyle.fluid,
              label: '流体',
              icon: Icons.waves_rounded,
            ),
          ],
          onSelected: motionNotifier.setStyle,
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            motionSettings.style.description,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: EdgeInsets.fromLTRB(compact ? 15 : 20, 14, compact ? 15 : 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '动画速度',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      '${motionSettings.speedScale.toStringAsFixed(1)}×',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: cs.primary,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: motionSettings.speedScale,
                  min: 0.5,
                  max: 2.0,
                  divisions: 15,
                  label: '${motionSettings.speedScale.toStringAsFixed(1)}×',
                  onChanged: motionNotifier.setSpeedScale,
                ),
                Text(
                  '仅调节界面过渡与手势回弹速度，不影响音频播放与歌词同步',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                const Divider(height: 22),
                Text(
                  '减少动态效果',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Md3eConnectedButtonGroup<ReduceMotionMode>(
                  dense: true,
                  expand: true,
                  selected: motionSettings.reduceMotion,
                  segments: const [
                    Md3eSegment(
                      value: ReduceMotionMode.system,
                      label: '跟随系统',
                    ),
                    Md3eSegment(
                      value: ReduceMotionMode.on,
                      label: '开启',
                    ),
                    Md3eSegment(
                      value: ReduceMotionMode.off,
                      label: '关闭',
                    ),
                  ],
                  onSelected: motionNotifier.setReduceMotion,
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    '歌词过渡动画',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text('关闭后歌词切行直接定位，减少滚动位移'),
                  value: motionSettings.lyricsTransitionEnabled,
                  onChanged: motionNotifier.setLyricsTransitionEnabled,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    '手势物理反馈',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text('拖动播放页与交互松手时保留惯性速度与弹簧回弹'),
                  value: motionSettings.gesturePhysicsEnabled,
                  onChanged: motionNotifier.setGesturePhysicsEnabled,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Desktop Lyrics Card
        if (DesktopLyricsService().showSettingsOption)
          ValueListenableBuilder<bool>(
            valueListenable: DesktopLyricsService().supportChanged,
            builder: (context, _, _) {
              final lyricsSupported = DesktopLyricsService().isSupported;
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(cardPad),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '桌面歌词',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    !lyricsSupported
                                        ? DesktopLyricsService().unavailableHint
                                        : Platform.isAndroid
                                        ? '启用时请允许显示在其他应用上层。拖动歌词可调整位置，锁定后可穿透触摸。'
                                        : Platform.isMacOS
                                        ? '可在桌面悬浮显示，也可放到系统菜单栏。'
                                        : Platform.isLinux
                                        ? (DesktopLyricsService()
                                                  .isLinuxWaylandToplevel
                                              ? '支持横排或竖排透明悬浮显示、拖动与锁定穿透；GNOME Wayland 下如需跨窗口置顶，可在窗口右键菜单或系统快捷键中开启「总在最前」。'
                                              : '可在桌面横排或竖排悬浮显示，拖动调整位置，锁定后可穿透点击。')
                                        : '可在桌面悬浮显示，也可嵌入 Windows 任务栏。',
                                    style: TextStyle(
                                      color: cs.onSurfaceVariant,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: lyricsSupported &&
                                  appearance.desktopLyricsEnabled,
                              onChanged: lyricsSupported
                                  ? (v) async {
                                      if (v &&
                                          !await DesktopLyricsService()
                                              .requestOverlay()) {
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                '未获得悬浮窗权限，桌面歌词未开启',
                                              ),
                                            ),
                                          );
                                        }
                                        return;
                                      }
                                      if (context.mounted) {
                                        appearanceNotifier
                                            .setDesktopLyricsEnabled(v);
                                      }
                                    }
                                  : null,
                            ),
                          ],
                        ),
                        if (lyricsSupported) ...[
                          const SizedBox(height: 14),
                          const LyricModePicker(),
                          if (appearance.desktopLyricsMode !=
                                  DesktopLyricsMode.taskbar ||
                              !Platform.isMacOS)
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('锁定歌词位置（穿透防误触）'),
                              subtitle: const Text('未锁定时可直接按住桌面歌词拖动到想要的位置'),
                              value: appearance.desktopLyricsLocked,
                              onChanged: (v) => appearanceNotifier
                                  .setDesktopLyricsLocked(v),
                            ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('显示歌词翻译'),
                            subtitle: const Text('同时作用于播放页与桌面歌词'),
                            value: appearance.showLyricTranslation,
                            onChanged: (v) => appearanceNotifier
                                .setShowLyricTranslation(v),
                          ),
                          const LyricStylePicker(),
                          const SizedBox(height: 14),
                          const LyricColorPicker(),
                          const SizedBox(height: 14),
                          const LyricSizePicker(),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),

        const StorageCard(),
        const SizedBox(height: 12),
        // Audio Quality Card
        Card(
          child: Padding(
            padding: EdgeInsets.all(cardPad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '播放音质清晰度',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '也可随时在底部播放栏或播放页右上角一键切换清晰度，切换后立即生效。',
                  style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: kAudioQualityOptions.map((opt) {
                    return Md3eChoicePill(
                      label: opt.title,
                      selected: _audioLevel == opt.key,
                      onTap: () async {
                        setState(() => _audioLevel = opt.key);
                        await MikazsukiMusicHandler().changeAudioLevel(opt.key);
                      },
                    );
                  }).toList(),
                ),
                if (Platform.isAndroid || Platform.isIOS) ...[
                  const Divider(height: 32),
                  Text('移动流量音质', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  const Text('每次开始在线播放时按当前网络选择音质。切换网络不会中断当前歌曲。'),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final level in ['', ...kAudioQualityOptions.map((e) => e.key)])
                        Md3eChoicePill(
                          label: level.isEmpty ? '跟随播放音质' :
                              kAudioQualityOptions.firstWhere((o) => o.key == level).title,
                          selected: _cellularLevel == level,
                          onTap: () async {
                            setState(() => _cellularLevel = level);
                            await MikazsukiMusicHandler().changeAudioLevel(level, cellular: true);
                          },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Account & Network Card (no developer jargon exposed by default)
        Card(
          child: Padding(
            padding: EdgeInsets.all(cardPad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '账号与连接',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            NeteaseApiService().hasCookie
                                ? '已登录网易云音乐账号'
                                : '登录后可同步个人歌单、红心喜欢与一起听',
                            style: TextStyle(
                              color: cs.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => context.push(AppRouter.login),
                      icon: const Icon(Icons.login_rounded, size: 18),
                      label: Text(
                        NeteaseApiService().hasCookie ? '切换账号' : '账号登录',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('同步听歌记录与时长到网易云'),
                  subtitle: const Text('自动计入最近播放、听歌排行与年度听歌报告'),
                  value: _scrobbleEnabled,
                  onChanged: (v) async {
                    setState(() => _scrobbleEnabled = v);
                    await NeteaseApiService().setScrobbleEnabled(v);
                  },
                ),
                const SizedBox(height: 6),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 6),
                  title: Text(
                    '高级网络选项',
                    style: TextStyle(
                      fontSize: 13,
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('代理环境下网易云直连'),
                      subtitle: Text(
                        Platform.isAndroid
                            ? '开启后自动绕过本地代理与支持绕过的系统 VPN，听歌不消耗代理流量；若需使用代理访问可关闭'
                            : '开启后网易云音乐接口与音频自动跳过环境变量代理，同时保留更新源的代理访问；若代理工具开启了全局虚拟网卡接管，请在代理规则中放行网易云',
                      ),
                      value: _directBypassEnabled,
                      onChanged: (v) async {
                        setState(() => _directBypassEnabled = v);
                        final status = await DirectNetworkService()
                            .setDirectBypassEnabled(v);
                        if (mounted && status != null) {
                          setState(() => _directNetStatus = status);
                        }
                      },
                    ),
                    if (Platform.isAndroid && _directNetStatus != null) ...[
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: _directNetStatus!.vpnBypassBlocked
                              ? cs.errorContainer
                              : (_directNetStatus!.vpnBypassed
                                    ? cs.primaryContainer
                                    : cs.surfaceContainerHigh),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _directNetStatus!.vpnBypassBlocked
                                  ? Icons.warning_amber_rounded
                                  : (_directNetStatus!.vpnBypassed
                                        ? Icons.verified_rounded
                                        : Icons.network_check_rounded),
                              size: 17,
                              color: _directNetStatus!.vpnBypassBlocked
                                  ? cs.onErrorContainer
                                  : (_directNetStatus!.vpnBypassed
                                        ? cs.onPrimaryContainer
                                        : cs.onSurfaceVariant),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _directNetStatus!.consumerSummary,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: _directNetStatus!.vpnBypassBlocked
                                      ? cs.onErrorContainer
                                      : (_directNetStatus!.vpnBypassed
                                            ? cs.onPrimaryContainer
                                            : cs.onSurfaceVariant),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '刷新连接状态',
                              visualDensity: VisualDensity.compact,
                              onPressed: _loadDirectNetworkStatus,
                              icon: const Icon(Icons.refresh_rounded, size: 17),
                            ),
                          ],
                        ),
                      ),
                    ],
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('使用自定义音乐服务地址'),
                      subtitle: const Text('默认已内置直连，普通用户无需开启'),
                      value: _useExternal,
                      onChanged: _toggleExternal,
                    ),
                    if (_useExternal) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: _apiController,
                        decoration: const InputDecoration(
                          hintText: 'http://127.0.0.1:3000',
                          prefixIcon: Icon(Icons.dns_rounded),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonalIcon(
                        onPressed: _testing ? null : _saveAndTest,
                        icon: _testing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.wifi_tethering_rounded,
                                size: 18,
                              ),
                        label: Text(_useExternal ? '保存并测试连接' : '检测网络连通性'),
                      ),
                    ),
                    if (_statusText != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: _statusOk
                              ? cs.primaryContainer
                              : cs.errorContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          _statusText!,
                          style: TextStyle(
                            color: _statusOk
                                ? cs.onPrimaryContainer
                                : cs.onErrorContainer,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Software Update & About Card
        Card(
          child: Padding(
            padding: EdgeInsets.all(cardPad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '检查更新与关于',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            "月律 · 当前版本 v${AppUpdateService.currentVersion}",
                            style: TextStyle(
                              color: cs.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _checkingUpdate ? null : _checkUpdate,
                      icon: _checkingUpdate
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.system_update_rounded, size: 18),
                      label: const Text('检查更新'),
                    ),
                  ],
                ),
                if (_downloadSource != null) ...[
                  const SizedBox(height: 16),
                  DownloadSourcePicker(
                    source: _downloadSource!,
                    onChanged: (v) => setState(() => _downloadSource = v),
                  ),
                ],
                if (_updateMessage != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: _updateHasNew
                          ? cs.primaryContainer
                          : cs.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _updateMessage!,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _updateHasNew
                            ? cs.onPrimaryContainer
                            : cs.onSurface,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _openReleasePage,
                      icon: const Icon(Icons.public_rounded, size: 17),
                      label: const Text('官方发布页 (music.mikazsuki.top)'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        ],
      ),
    );
  }
}

class StylePresetPicker extends StatelessWidget {
  const StylePresetPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final UiStylePreset value;
  final ValueChanged<UiStylePreset> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (context, constraints) {
        final cards = UiStylePreset.values.map((style) {
          final selected = value == style;
          return MotionPressScale(
            pressedScale: 0.97,
            scene: MotionScene.buttonFeedback,
            child: Material(
              animationDuration: const Duration(milliseconds: 180),
              color: selected
                  ? cs.primaryContainer.withAlpha(isDark ? 115 : 135)
                  : (isDark
                        ? cs.surfaceContainerLow
                        : cs.surfaceContainerLowest),
              shape: squircleShape(
                18,
                side: BorderSide(
                  color: selected
                      ? cs.safePrimaryFill
                      : cs.outlineVariant.withAlpha(isDark ? 65 : 95),
                  width: 1.8,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: squircleShape(18),
                onTap: () {
                  if (!selected) HapticFeedback.selectionClick();
                  onChanged(style);
                },
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              style.label,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: selected ? cs.accentInk : cs.onSurface,
                              ),
                            ),
                          ),
                          Opacity(
                            opacity: selected ? 1 : 0,
                            child: Icon(
                              Icons.check_circle_rounded,
                              size: 18,
                              color: cs.accentInk,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        style.description,
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList();
        const gap = 10.0;
        if (constraints.maxWidth <
            cards.length * (36 + 132 * scale) + gap * (cards.length - 1)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: gap,
            children: cards,
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: gap,
            children: [for (final card in cards) Expanded(child: card)],
          ),
        );
      },
    );
  }
}
