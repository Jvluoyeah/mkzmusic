import 'common/music_storage.dart';
import 'common/apple_options.dart';
import 'common/windows_preferences.dart';
import 'package:mikazsukis_playlist/common/app_name.dart';
import 'dart:io';
import 'common/player_keys.dart';
import 'dart:ui';

import 'package:audio_service/audio_service.dart';
import 'common/android_media_lyrics.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/desktop_lyrics_service.dart';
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
import 'package:mikazsukis_playlist/router/router.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:mikazsukis_playlist/widgets/we_slider/weslide_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get_it/get_it.dart';
import 'package:media_kit/media_kit.dart';
import 'package:nb_utils/nb_utils.dart';
import 'package:window_manager/window_manager.dart';

import 'common/mikazsuki_music_handler.dart';

bool isDirectNeteaseHost(String host) {
  final h = host.toLowerCase();
  const suffixes = [
    '163.com',
    '126.net',
    '127.net',
    'netease.com',
    '163yun.com',
  ];
  for (final s in suffixes) {
    if (h == s || h.endsWith('.$s')) return true;
  }
  return false;
}

class _NeteaseHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.userAgent = kNeteaseMediaHeaders['User-Agent'];
    client.findProxy = (uri) {
      if (isDirectNeteaseHost(uri.host)) return 'DIRECT';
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
  try {
    await initialize();
  } catch (e) {
    debugPrint('nb_utils initialize error: $e');
  }

  getIt.registerSingleton<WeSlideController>(
    WeSlideController(initial: true),
    instanceName: 'footer',
  );
  getIt.registerSingleton<WeSlideController>(
    WeSlideController(),
    instanceName: 'panel',
  );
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

final GetIt getIt = GetIt.instance;

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final appearance = ref.watch(appearanceProvider);
    final motionSettings = ref.watch(motionProvider);
    final skinState = ref.watch(skinProvider);
    final activeSkin = skinState.activeSkin;
    final dynamicColor = appearance.followCoverColor
        ? ref.watch(dynamicColorProvider).value
        : null;
    final effectiveSeed = dynamicColor?.primary ?? appearance.seedColor;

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
      DesktopLyricsService().applySettings(
        enabled: appearance.desktopLyricsEnabled,
        mode: appearance.desktopLyricsMode,
        locked: appearance.desktopLyricsLocked,
        showTranslation: Platform.isMacOS &&
                appearance.desktopLyricsMode == DesktopLyricsMode.taskbar
            ? appearance.menuLyricsTranslation
            : appearance.showLyricTranslation,
        fontSize: appearance.activeFontSize,
        crossSize: appearance.crossSize,
        taskbarFontPercent: appearance.taskbarFontPercent,
        widthPercent: appearance.lyricWidth,
        font: appearance.lyricFont,
        outline: appearance.lyricOutline,
        accentColor: effectiveSeed,
      );
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        return ScreenUtilInit(
          designSize: Size(width, height),
          minTextAdapt: true,
          splitScreenMode: true,
          builder: (_, __) => LiquidGlassWidgets.wrap(
            brightnessResolver: Theme.maybeBrightnessOf,
            theme: appearance.liquidGlassLevel == LiquidGlassLevel.ultra
                ? const GlassThemeData.ios27()
                : const GlassThemeData.ios26(),
            child: MaterialApp.router(
              title: appDisplayName,
              debugShowCheckedModeBanner: false,
              scrollBehavior: const AppScrollBehavior(),
              themeMode: appearance.themeMode,
              darkTheme: AppTheme.buildDark(
                seedColor: effectiveSeed,
                overrideSkinColors:
                    appearance.overrideSkinColors || dynamicColor != null,
                schemeStyle: appearance.schemeStyle,
                uiStyle: appearance.uiStyle,
                skin: activeSkin,
              ),
              theme: AppTheme.buildLight(
                seedColor: effectiveSeed,
                overrideSkinColors:
                    appearance.overrideSkinColors || dynamicColor != null,
                schemeStyle: appearance.schemeStyle,
                uiStyle: appearance.uiStyle,
                skin: activeSkin,
              ),
              builder: (context, child) => RepaintBoundary(
                key: colorSampleKey,
                child: MotionTheme(
                  data: MotionThemeData(
                    settings: motionSettings,
                    systemReduceMotion:
                        MediaQuery.maybeDisableAnimationsOf(context) ?? false,
                  ),
                  child: Md3eGlassScope(
                    level: appearance.liquidGlassLevel,
                    tint: appearance.liquidGlassTint,
                    child: _SkinBackdropShell(child: child),
                  ),
                ),
              ),
              routerConfig: router,
            ),
          ),
        );
      },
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
