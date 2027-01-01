import 'common/music_storage.dart';
import 'common/apple_options.dart';
import 'common/windows_preferences.dart';
import 'common/windows_tray.dart';
import 'package:mikazsukis_playlist/common/app_name.dart';
import 'dart:io';
import 'common/player_keys.dart';
import 'dart:ui';

import 'package:audio_service/audio_service.dart';
import 'common/android_media_lyrics.dart';
import 'common/linux_mpris.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/desktop_lyrics_service.dart';
import 'package:mikazsukis_playlist/common/direct_network_service.dart';
import 'package:mikazsukis_playlist/common/obs_overlay_service.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/skin_model.dart';
import 'package:mikazsukis_playlist/common/skin_service.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/core/motion/motion.dart';
import 'package:mikazsukis_playlist/widgets/color_picker.dart';
import 'package:mikazsukis_playlist/common/values/app_theme.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';
import 'package:mikazsukis_playlist/common/netease_network.dart';
import 'package:mikazsukis_playlist/router/router.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import 'common/mikazsuki_music_handler.dart';

export 'common/netease_network.dart' show isDirectNeteaseHost;

class _NeteaseHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.userAgent = kNeteaseMediaHeaders['User-Agent'];
    client.findProxy = (uri) {
      if (DirectNetworkService().directBypassEnabled &&
          isDirectNeteaseHost(uri.host)) {
        return 'DIRECT';
      }
      return HttpClient.findProxyFromEnvironment(uri);
    };
    return client;
  }
}

/// Enables mouse, trackpad, touch, and stylus dragging on desktop & mobile.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.unknown,
  };
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LiquidGlassWidgets.initialize();
  if (Platform.isWindows) WindowsPreferences.install();

  // Global error guards so transient UI/async errors never crash the player
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('Unhandled async error: $error\n$stack');
    return true;
  };

  HttpOverrides.global = _NeteaseHttpOverrides();
  try {
    await DirectNetworkService().init();
  } catch (e) {
    debugPrint('DirectNetworkService init error: $e');
  }
  MediaKit.ensureInitialized();

  try {
    await AppearanceNotifier.ensureInitialized();
    await MotionNotifier.ensureInitialized();
    await AppleOptionsController.init();
  } catch (e) {
    debugPrint('AppearanceNotifier init error: $e');
  }
  try {
    await SkinNotifier.ensureInitialized();
  } catch (e) {
    debugPrint('SkinNotifier init error: $e');
  }
  await initWindow();
  await playerKeys.init();
  try {
    await NeteaseApiService().init();
  } catch (e) {
    debugPrint('NeteaseApiService init error: $e');
  }
  try {
    await initMedia();
  } catch (e) {
    debugPrint('initMedia error: $e');
  }
  try {
    await DesktopLyricsService().start();
  } catch (e) {
    debugPrint('DesktopLyricsService start error: $e');
  }
  if (ObsOverlayService().isSupported) {
    try {
      await ObsOverlayService().init();
    } catch (e) {
      debugPrint('ObsOverlayService init error: $e');
    }
  }
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const ProviderScope(child: MyApp()));
  MusicStorage.maintain();
}

Future<void> initWindow() async {
  if (!kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
    await windowManager.ensureInitialized();
    final windowOptions = WindowOptions(
      size: Size(1180, 760),
      minimumSize: Size(860, 600),
      center: true,
      backgroundColor: Platform.isMacOS ? null : Colors.transparent,
      skipTaskbar: false,
      title: appDisplayName,
      titleBarStyle: Platform.isWindows ? TitleBarStyle.hidden : null,
    );
    windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  } else if (!kIsWeb && Platform.isAndroid) {
    try {
      await FlutterDisplayMode.setHighRefreshRate();
    } catch (_) {}
  }
}

Future<void> initMedia() async {
  if (Platform.isLinux) {
    final player = MikazsukiMusicHandler();
    await player.init();
    try {
      // Export one session only. The default plugin ignores relative seeks.
      await LinuxMpris(player).start();
    } catch (_) {
      // Playback must still work without a session bus.
      debugPrint('Linux media controls unavailable');
    }
    return;
  }
  final prefs = Platform.isAndroid
      ? await SharedPreferences.getInstance()
      : null;
  await AudioService.init(
    builder: () => prefs == null
        ? MikazsukiMusicHandler()
        : AndroidMediaLyrics(MikazsukiMusicHandler(), prefs),
    config: AudioServiceConfig(
      androidNotificationChannelId: 'com.mikazsuki.playlist.channel.audio',
      androidNotificationChannelName:
          PlatformDispatcher.instance.locale.languageCode == 'zh'
          ? '月律音乐播放'
          : 'Lunote playback',
      androidNotificationChannelDescription: '系统媒体播放控制与锁屏封面显示',
      androidNotificationIcon: 'drawable/ic_stat_music',
      androidNotificationOngoing: true,
      androidShowNotificationBadge: true,
      preloadArtwork: false,
      artDownscaleWidth: 300,
      artDownscaleHeight: 300,
    ),
  );
  await MikazsukiMusicHandler().init();
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final themeCfg = ref.watch(
      appearanceProvider.select(
        (a) => (
          a.themeMode,
          a.seedColor,
          a.followCoverColor,
          a.overrideSkinColors,
          a.schemeStyle,
          a.uiStyle,
          a.liquidGlassLevel,
        ),
      ),
    );
    final lyricsCfg = ref.watch(
      appearanceProvider.select(
        (a) => (
          a.desktopLyricsEnabled,
          a.desktopLyricsMode,
          a.desktopLyricsLocked,
          a.showLyricTranslation,
          a.menuLyricsTranslation,
          a.activeFontSize,
          a.crossSize,
          a.taskbarFontPercent,
          a.lyricWidth,
          a.lyricFont,
          a.lyricOutline,
          a.taskbarStackedTranslation,
        ),
      ),
    );
    final activeSkin = ref.watch(skinProvider.select((s) => s.activeSkin));
    final dynamicColor = themeCfg.$3
        ? ref.watch(dynamicColorProvider).value
        : null;
    final effectiveSeed = dynamicColor?.primary ?? themeCfg.$2;
    final resolvedLyricColors = ref.watch(
      appearanceProvider.select((a) => a.resolveLyricColors(effectiveSeed)),
    );

    // Sync desktop lyrics overlay & bind native overlay hover toolbar callbacks
    final appearanceNotifier = ref.read(appearanceProvider.notifier);
    DesktopLyricsService().onOverlayAction = (action) {
      final cur = ref.read(appearanceProvider);
      switch (action) {
        case 'menuTranslation':
          appearanceNotifier.setMenuLyricsTranslation(!cur.menuLyricsTranslation);
          break;
        case 'toggleMode':
          appearanceNotifier.setDesktopLyricsMode(
            cur.desktopLyricsMode != DesktopLyricsMode.taskbar
                ? DesktopLyricsMode.taskbar
                : DesktopLyricsMode.floating,
          );
          break;
        case 'lock':
          appearanceNotifier.setDesktopLyricsLocked(!cur.desktopLyricsLocked);
          break;
        case 'close':
          appearanceNotifier.setDesktopLyricsEnabled(false);
          break;
      }
    };

    WidgetsBinding.instance.addPostFrameCallback((_) {
      syncLinuxWindowTheme(themeCfg.$1);
      DesktopLyricsService().applySettings(
        enabled: lyricsCfg.$1,
        mode: lyricsCfg.$2,
        locked: lyricsCfg.$3,
        showTranslation: Platform.isMacOS &&
                lyricsCfg.$2 == DesktopLyricsMode.taskbar
            ? lyricsCfg.$5
            : lyricsCfg.$4,
        fontSize: lyricsCfg.$6,
        crossSize: lyricsCfg.$7,
        taskbarFontPercent: lyricsCfg.$8,
        taskbarStackedTranslation: lyricsCfg.$12,
        widthPercent: lyricsCfg.$9,
        font: lyricsCfg.$10,
        outline: lyricsCfg.$11,
        accentColor: effectiveSeed,
        lyricColors: resolvedLyricColors,
      );
    });

    final overrideSkin = themeCfg.$4 || dynamicColor != null;
    final darkTheme = AppTheme.buildDark(
      seedColor: effectiveSeed,
      overrideSkinColors: overrideSkin,
      schemeStyle: themeCfg.$5,
      uiStyle: themeCfg.$6,
      skin: activeSkin,
      backButtonIconBuilder: _buildGlassBackButtonIcon,
    );
    final lightTheme = AppTheme.buildLight(
      seedColor: effectiveSeed,
      overrideSkinColors: overrideSkin,
      schemeStyle: themeCfg.$5,
      uiStyle: themeCfg.$6,
      skin: activeSkin,
      backButtonIconBuilder: _buildGlassBackButtonIcon,
    );

    return LiquidGlassWidgets.wrap(
      brightnessResolver: Theme.maybeBrightnessOf,
      theme: themeCfg.$7 == LiquidGlassLevel.ultra
          ? const GlassThemeData.ios27()
          : const GlassThemeData.ios26(),
      child: MaterialApp.router(
        title: appDisplayName,
        debugShowCheckedModeBanner: false,
        scrollBehavior: const AppScrollBehavior(),
        themeMode: themeCfg.$1,
        darkTheme: darkTheme,
        theme: lightTheme,
        builder: (context, child) => RepaintBoundary(
          key: colorSampleKey,
          child: _AppLiveScopes(child: child),
        ),
        routerConfig: router,
      ),
    );
  }
}

Widget _buildGlassBackButtonIcon(BuildContext context) {
  return IgnorePointer(
    child: Md3eGlassIconButton(
      icon: Icons.arrow_back_rounded,
      onPressed: null,
      iconColor: Theme.of(context).colorScheme.onSurface,
      size: 38,
      iconSize: 19,
    ),
  );
}

/// Hosts high-frequency motion and liquid-glass tint scopes inside
/// [MaterialApp.router]'s builder so dragging the Liquid Glass slider or
/// switching motion presets never rebuilds [MaterialApp] or recomputes themes.
class _AppLiveScopes extends ConsumerWidget {
  final Widget? child;

  const _AppLiveScopes({required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final motionSettings = ref.watch(motionProvider);
    final glass = ref.watch(
      appearanceProvider.select(
        (a) => (a.liquidGlassLevel, a.liquidGlassTint),
      ),
    );
    return MotionTheme(
      data: MotionThemeData(
        settings: motionSettings,
        systemReduceMotion:
            MediaQuery.maybeDisableAnimationsOf(context) ?? false,
      ),
      child: Md3eGlassScope(
        level: glass.$1,
        tint: glass.$2,
        child: _SkinBackdropShell(child: child),
      ),
    );
  }
}

class _SkinBackdropShell extends StatelessWidget {
  final Widget? child;

  const _SkinBackdropShell({required this.child});

  @override
  Widget build(BuildContext context) {
    final skinTheme = AppSkinTheme.of(context);
    final content = child ?? const SizedBox.shrink();
    if (!skinTheme.hasBackgroundImage) {
      return content;
    }

    final cs = Theme.of(context).colorScheme;
    final imageWidget = skinTheme.backgroundAssetPath != null
        ? Image.asset(
            skinTheme.backgroundAssetPath!,
            fit: skinTheme.backgroundFit,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          )
        : Image.file(
            skinTheme.backgroundImageFile!,
            fit: skinTheme.backgroundFit,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          );
    final imageLayer = Opacity(
      opacity: skinTheme.backgroundOpacity.clamp(0.0, 1.0),
      child: imageWidget,
    );

    return ColoredBox(
      color: cs.surface,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (skinTheme.backgroundBlur > 0.1)
            ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: skinTheme.backgroundBlur,
                sigmaY: skinTheme.backgroundBlur,
              ),
              child: imageLayer,
            )
          else
            imageLayer,
          if (skinTheme.overlayOpacity > 0.001)
            ColoredBox(
              color: (skinTheme.overlayScrim ?? cs.surface).withValues(
                alpha: skinTheme.overlayOpacity.clamp(0.0, 0.85),
              ),
            ),
          content,
        ],
      ),
    );
  }
}
