import 'dart:io' show Platform;
import 'dart:math' as math;
import '../../common/apple_options.dart';
import '../../router/app_pages.dart';
import '../../widgets/lyric/apple_words.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, HapticFeedback;
import '../../widgets/apple_now_playing_backdrop.dart';
import '../../widgets/player_lighting.dart';
import '../../widgets/window_header.dart';
import '../catalog.dart';
import 'cover_lyrics_pager.dart';
import 'dart:async';
import 'dart:ui' as ui;
import '../../common/player_keys.dart';
import '../setting/player_options.dart';

import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/desktop_lyrics_service.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/core/motion/motion.dart';
import 'package:mikazsukis_playlist/pages/main/provider.dart';
import 'package:mikazsukis_playlist/pages/play/provider.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import '../../widgets/playback_seek_bar.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';
import 'package:mikazsukis_playlist/widgets/lyric/mode/lyric_line.dart';
import 'package:mikazsukis_playlist/widgets/player_sheets.dart';
import 'package:mikazsukis_playlist/widgets/song_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

part 'apple_stage.dart';

final playerAudioProvider = Provider((ref) => MikazsukiMusicHandler());

final Map<int, ThemeData> _immersiveDarkThemeCache = {};
final Map<int, ThemeData> _mobileEdgeThemeCache = {};
final Map<int, ThemeData> _edgeCoverThemeCache = {};

ThemeData _cachedPlayerTheme(
  Map<int, ThemeData> cache,
  Color seed,
  ThemeData Function() builder,
) {
  final key = seed.toARGB32();
  final existing = cache[key];
  if (existing != null) return existing;
  if (cache.length >= 12) {
    cache.remove(cache.keys.first);
  }
  return cache[key] = builder();
}

ThemeData _immersiveDarkTheme(Color accent) =>
    _cachedPlayerTheme(_immersiveDarkThemeCache, accent, () {
      final palette =
          ColorScheme.fromSeed(
            seedColor: accent,
            brightness: Brightness.dark,
          ).copyWith(
            primary: Colors.white,
            secondary: accent,
            onPrimary: const Color(0xff181820),
            onSurface: Colors.white,
            onSurfaceVariant: Colors.white70,
            secondaryContainer: Colors.white12,
            onSecondaryContainer: Colors.white,
          );
      return ThemeData(
        colorScheme: palette,
        useMaterial3: true,
        fontFamily: 'NotoSansSC',
      );
    });

ThemeData _mobileEdgeTheme(Color seed) =>
    _cachedPlayerTheme(_mobileEdgeThemeCache, seed, () {
      final colors =
          ColorScheme.fromSeed(
            seedColor: seed,
            brightness: Brightness.dark,
          ).copyWith(
            primary: Colors.white,
            onPrimary: Colors.black,
            onSurface: Colors.white,
            onSurfaceVariant: Colors.white70,
            secondaryContainer: Colors.white12,
            onSecondaryContainer: Colors.white,
            primaryContainer: Colors.white24,
            onPrimaryContainer: Colors.white,
          );
      return ThemeData(
        colorScheme: colors,
        fontFamily: 'NotoSansSC',
        useMaterial3: true,
      );
    });

ThemeData _edgeCoverTheme(Color seed) =>
    _cachedPlayerTheme(_edgeCoverThemeCache, seed, () {
      final dark =
          ColorScheme.fromSeed(
            seedColor: seed,
            brightness: Brightness.dark,
          ).copyWith(
            onSurface: Colors.white,
            onSurfaceVariant: Colors.white,
            primary: Colors.white,
            secondaryContainer: Colors.white12,
            onSecondaryContainer: Colors.white,
          );
      return ThemeData(
        colorScheme: dark,
        fontFamily: 'NotoSansSC',
        useMaterial3: true,
      );
    });

class DesktopPlayPage extends ConsumerStatefulWidget {
  final bool immersive;
  const DesktopPlayPage({super.key, this.immersive = false});

  @override
  ConsumerState<DesktopPlayPage> createState() => _DesktopPlayPageState();
}

class _DesktopPlayPageState extends ConsumerState<DesktopPlayPage> {
  Timer? _prefetch;
  String? _candidate;

  void _scheduleLyrics(String? id) {
    if (_candidate == id) return;
    _candidate = id;
    _prefetch?.cancel();
    if (id == null) return;
    _prefetch = Timer(const Duration(seconds: 3), () {
      if (mounted && TickerMode.of(context)) {
        ref.read(upcomingLyricsProvider).prepare(id);
      }
    });
  }

  final PageController _mobilePageController = PageController();
  final GlobalKey _mobileSeekBarKey = GlobalKey();
  // The pager saves a double. The nested lyric list stores an ItemPosition.
  final _lyricStorage = PageStorageBucket();

  @override
  void dispose() {
    _prefetch?.cancel();
    _mobilePageController.dispose();
    super.dispose();
  }

  void _switchMobilePage(int index) {
    if (!_mobilePageController.hasClients) return;
    HapticFeedback.selectionClick();
    if (MediaQuery.disableAnimationsOf(context)) {
      _mobilePageController.jumpToPage(index);
      return;
    }
    _mobilePageController.animateToPage(
      index,
      duration: CoverLyricsPhysics.duration,
      curve: CoverLyricsPhysics.curve,
    );
  }

  bool _canStartMobileDismiss(Offset globalPosition, {required bool landscape}) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final sys = MediaQuery.systemGestureInsetsOf(context);
    // Respect OS notification shade, bottom gesture bar, and edge-back zones.
    final topGuard = math.max(pad.top, sys.top) + 4.0;
    final bottomGuard = math.max(pad.bottom, sys.bottom) + 4.0;
    final leftGuard = math.max(sys.left, 20.0);
    final rightGuard = math.max(sys.right, 20.0);
    if (globalPosition.dy <= topGuard ||
        globalPosition.dy >= size.height - bottomGuard ||
        globalPosition.dx <= leftGuard ||
        globalPosition.dx >= size.width - rightGuard) {
      return false;
    }

    // Never steal slightly diagonal drags starting on the seek bar.
    final seekBox =
        _mobileSeekBarKey.currentContext?.findRenderObject() as RenderBox?;
    if (seekBox != null && seekBox.hasSize) {
      final topLeft = seekBox.localToGlobal(Offset.zero);
      final seekRect = (topLeft & seekBox.size).inflate(14.0);
      if (seekRect.contains(globalPosition)) {
        return false;
      }
    }

    if (landscape) {
      // In landscape, only pull down from the top bar zone so lyrics stay scrollable.
      return globalPosition.dy <= pad.top + 96;
    }
    final page = _mobilePageController.hasClients
        ? (_mobilePageController.page ?? 0.0)
        : 0.0;
    // On the cover page (page 0), swipe down from anywhere; on the lyrics page
    // (page 1), restrict drag-to-dismiss to the top handle & header bar so
    // vertical lyric scrolling is never hijacked.
    if (page >= 0.5) {
      return globalPosition.dy <= pad.top + 132;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final appearance = ref.watch(appearanceProvider);
    final appearanceNotifier = ref.read(appearanceProvider.notifier);
    final media = ref.watch(mediaItemProvider).value;
    final handler = ref.watch(playerAudioProvider);
    // Select only structural playback fields so position/buffer updates never
    // trigger a full play-page rebuild or ThemeData recomputation.
    final playback = ref.watch(
      playbackStateProvider.select((s) {
        final v = s.value;
        if (v == null) return null;
        return (
          playing: v.playing,
          queueIndex: v.queueIndex,
          repeatMode: v.repeatMode,
          shuffleMode: v.shuffleMode,
          processingState: v.processingState,
          dice: handler.diceEnabled,
        );
      }),
    );
    final playbackState = playback == null
        ? null
        : PlaybackState(
            playing: playback.playing,
            queueIndex: playback.queueIndex,
            repeatMode: playback.repeatMode,
            shuffleMode: playback.shuffleMode,
            processingState: playback.processingState,
          );
    final options = appearance.appleNowPlaying
        ? ref.watch(appleOptionsProvider)
        : const AppleOptions();
    final appleStage =
        appearance.appleNowPlaying &&
        (widget.immersive ||
            (desktopPlayer &&
                MediaQuery.sizeOf(context).width >= 820 &&
                MediaQuery.sizeOf(context).height >= 540));
    final lyricsAsync =
        appleStage &&
            options[AppleOption.view] == 1 &&
            !options.enabled(AppleOption.preview)
        ? const AsyncData<List<LyricLine>>([])
        : ref.watch(getMediaLyricProvider);
    final isPlaying = playback?.playing ?? false;
    final index = playback?.queueIndex;
    String? next;
    if (appearance.appleNowPlaying &&
        isPlaying &&
        index != null &&
        index >= 0 &&
        playback?.shuffleMode != AudioServiceShuffleMode.all &&
        playback?.repeatMode != AudioServiceRepeatMode.one &&
        (!appleStage ||
            options[AppleOption.view] != 1 ||
            options.enabled(AppleOption.preview))) {
      final queue = handler.queue.value;
      if (index + 1 < queue.length && queue[index].id == media?.id) {
        next = queue[index + 1].id;
      }
    }
    _scheduleLyrics(next);
    final width = MediaQuery.sizeOf(context).width;
    final height = MediaQuery.sizeOf(context).height;
    final landscape = height < 540 && width > height && width >= 550;
    final isWide = width >= 820;

    if (appleStage) {
      return _AppleStage(
        full: widget.immersive,
        media: media,
        handler: handler,
        playing: isPlaying,
        playback: playbackState,
        lyrics: lyricsAsync,
        options: options,
      );
    }
    if (widget.immersive) {
      final url = media?.artUri?.toString() ?? '';
      final accent = cs.primary;
      final theme = _immersiveDarkTheme(accent);
      return Theme(
        data: theme,
        child: Material(
          color: const Color(0xff14141b),
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 850),
                  layoutBuilder: (current, previous) => Stack(
                    fit: StackFit.expand,
                    children: [...previous, ?current],
                  ),
                  child: Stack(
                    key: ValueKey(url),
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: accent.withAlpha(110)),
                      if (url.isNotEmpty)
                        ImageFiltered(
                          imageFilter: ui.ImageFilter.blur(
                            sigmaX: 70,
                            sigmaY: 70,
                            tileMode: ui.TileMode.clamp,
                          ),
                          child: CachedImage(
                            imageUrl: url,
                            borderRadius: 0,
                            pWidth: 160,
                            pHeight: 160,
                          ),
                        ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0x66080612),
                              Color(0xa6090914),
                              Color(0xd9090810),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: width * .043,
                    vertical: height * .025,
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          IconButton(
                            tooltip: '退出全屏 (Esc)',
                            onPressed: () =>
                                playerKeys.onAction?.call(PlayerAction.screen),
                            icon: const Icon(
                              Icons.fullscreen_exit_rounded,
                              size: 29,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              media?.album ?? '正在播放',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (media != null && !media.id.startsWith('file:'))
                            IconButton(
                              tooltip: '喜欢歌曲',
                              onPressed: () => ref
                                  .read(likedSongsProvider.notifier)
                                  .toggleLike(media.id),
                              icon: Icon(
                                ref.watch(likedSongsProvider).contains(media.id)
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                              ),
                            ),
                          IconButton(
                            tooltip: appearance.appleNowPlaying
                                ? '关闭 Apple Music 沉浸效果'
                                : '开启 Apple Music 沉浸效果',
                            isSelected: appearance.appleNowPlaying,
                            selectedIcon: const Icon(
                              Icons.auto_awesome_rounded,
                            ),
                            onPressed: () =>
                                appearanceNotifier.setAppleNowPlaying(
                                  !appearance.appleNowPlaying,
                                ),
                            icon: const Icon(Icons.auto_awesome_outlined),
                          ),
                          IconButton(
                            tooltip: '歌词动效',
                            onPressed: () => appearance.appleNowPlaying
                                ? _appleSettings(context)
                                : showEffects(context),
                            icon: const Icon(Icons.motion_photos_on_outlined),
                          ),
                          IconButton(
                            tooltip: '歌词翻译',
                            isSelected: appearance.showLyricTranslation,
                            selectedIcon: const Icon(Icons.translate_rounded),
                            onPressed: () =>
                                appearanceNotifier.setShowLyricTranslation(
                                  !appearance.showLyricTranslation,
                                ),
                            icon: const Icon(
                              Icons.translate_rounded,
                              color: Colors.white54,
                            ),
                          ),
                          IconButton(
                            tooltip: '播放列表',
                            onPressed: () => showPlayQueueSheet(context),
                            icon: const Icon(Icons.queue_music_rounded),
                          ),
                          if (width > 900) ...[
                            const SizedBox(width: 12),
                            StreamBuilder<double>(
                              stream: handler.volumeStream,
                              initialData: handler.currentVolume,
                              builder: (_, snap) {
                                final vol = (snap.data ?? 80).clamp(0.0, 100.0);
                                return Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: vol == 0 ? '取消静音' : '静音',
                                      onPressed: () => handler.toggleMute(),
                                      icon: Icon(
                                        vol == 0
                                            ? Icons.volume_off_rounded
                                            : (vol < 50
                                                  ? Icons.volume_down_rounded
                                                  : Icons.volume_up_rounded),
                                        size: 19,
                                      ),
                                    ),
                                    SizedBox(
                                      width: 128,
                                      child: Slider(
                                        value: vol,
                                        max: 100,
                                        onChanged: handler.setVolume,
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(
                              flex: 4,
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 510,
                                  ),
                                  child: _CoverAndControls(
                                    immersive: true,
                                    showVolume: true,
                                    songKey: media?.id ?? 'none',
                                    mediaTitle: media?.title ?? '未在播放',
                                    mediaArtist: media?.artist ?? '请选择一首歌曲',
                                    artUrl: url,
                                    fallbackDuration:
                                        media?.duration ?? Duration.zero,
                                    isPlaying: isPlaying,
                                    handler: handler,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: width * .055),
                            Expanded(
                              flex: 5,
                              child: _AutoScrollLyricsPanel(
                                immersive: true,
                                appleStyle: appearance.appleNowPlaying,
                                lyricsAsync: lyricsAsync,
                                handler: handler,
                                showTranslation:
                                    appearance.showLyricTranslation,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final artUrl = media?.artUri?.toString() ?? '';
    final accent = appearance.followCoverColor
        ? (ref.watch(dynamicColorProvider).value?.primary ?? cs.primary)
        : cs.primary;
    if (!desktopPlayer || !isWide || landscape) {
      final useApple = appearance.appleNowPlaying;
      final edge = !useApple;
      final mobileTheme = useApple
          ? buildAppleNowPlayingTheme(accent)
          : _mobileEdgeTheme(cs.primary);
      return Theme(
        data: mobileTheme,
        child: MotionDragDismissContainer(
          enabled: !desktopPlayer && !widget.immersive,
          canStartDrag: (pos) =>
              _canStartMobileDismiss(pos, landscape: landscape),
          onDismiss: () {
            AppPages.markMobilePlayerDragDismissed();
            if (context.canPop()) context.pop();
          },
          child: Material(
            color: useApple ? const Color(0xFF0E1016) : const Color(0xFF101119),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Keep the pager mounted even when the artwork mode changes.
                AnimatedSwitcher(
                  duration: MotionTheme.of(context).coverCrossfade,
                  switchInCurve: MotionCurves.coverCrossfade,
                  layoutBuilder: (current, previous) => Stack(
                    fit: StackFit.expand,
                    children: [if (previous.isNotEmpty) previous.last, ?current],
                  ),
                  child: useApple
                      ? AppleFluidBackdrop(
                          options: options,
                          artUrl: artUrl,
                          accentColor: accent,
                          isPlaying: isPlaying,
                        )
                      : artUrl.isNotEmpty
                      ? _PhoneArtwork(
                          url: artUrl,
                          landscape: landscape,
                          controller: _mobilePageController,
                        )
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: const Alignment(0, -0.3),
                              radius: 1.15,
                              colors: [
                                accent.withAlpha(90),
                                const Color(0xFF101119),
                              ],
                            ),
                          ),
                        ),
                ),
                Builder(
                  builder: (context) {
                    if (landscape) {
                      return SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  children: [
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: SizedBox(
                                        width:
                                            ((MediaQuery.sizeOf(context).width -
                                                        36) /
                                                    2)
                                                .clamp(300.0, 600.0),
                                        child: Row(
                                          children: [
                                            IconButton(
                                              tooltip: '返回',
                                              onPressed: () {
                                                if (context.canPop()) {
                                                  context.pop();
                                                }
                                              },
                                              icon: const Icon(
                                                Icons.keyboard_arrow_down_rounded,
                                              ),
                                            ),
                                            const Spacer(),
                                            IconButton(
                                              tooltip: '歌词动效',
                                              onPressed: () =>
                                                  appearance.appleNowPlaying
                                                  ? _appleSettings(context)
                                                  : showEffects(context),
                                              icon: const Icon(
                                                Icons.motion_photos_on_outlined,
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: '歌词翻译',
                                              isSelected:
                                                  appearance.showLyricTranslation,
                                              onPressed: () => appearanceNotifier
                                                  .setShowLyricTranslation(
                                                    !appearance
                                                        .showLyricTranslation,
                                                  ),
                                              icon: const Icon(
                                                Icons.translate_rounded,
                                              ),
                                            ),
                                            if (media != null)
                                              SongMoreButton(song: media),
                                            IconButton(
                                              tooltip: '播放队列',
                                              onPressed: () =>
                                                  showPlayQueueSheet(context),
                                              icon: const Icon(
                                                Icons.queue_music_rounded,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: _CoverAndControls(
                                        backdrop: edge,
                                        songKey: media?.id ?? 'none',
                                        mediaTitle: media?.title ?? '未在播放',
                                        mediaArtist: media?.artist ?? '请选择一首歌曲',
                                        artUrl: media?.artUri?.toString() ?? '',
                                        fallbackDuration:
                                            media?.duration ?? Duration.zero,
                                        isPlaying: isPlaying,
                                        handler: handler,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _AutoScrollLyricsPanel(
                                  edgeCover: edge,
                                  immersive: appearance.appleNowPlaying,
                                  appleStyle: appearance.appleNowPlaying,
                                  lyricsAsync: lyricsAsync,
                                  handler: handler,
                                  showTranslation:
                                      appearance.showLyricTranslation,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    return _buildMobilePortraitPlayer(
                      edge: edge,
                      context: context,
                      cs: mobileTheme.colorScheme,
                      appearance: appearance,
                      appearanceNotifier: appearanceNotifier,
                      media: media,
                      playback: playbackState,
                      lyricsAsync: lyricsAsync,
                      handler: handler,
                      isPlaying: isPlaying,
                      width: width,
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
    }

    final toolbar = Builder(
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Row(
          children: [
            IconButton.filledTonal(
              tooltip: '返回',
              onPressed: () {
                if (context.canPop()) context.pop();
              },
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
            ),
            const SizedBox(width: 12),
            if (desktopPlayer)
              IconButton(
                tooltip: appearance.appleNowPlaying
                    ? '关闭 Apple Music 沉浸效果'
                    : '开启 Apple Music 沉浸效果',
                icon: Icon(
                  appearance.appleNowPlaying
                      ? Icons.auto_awesome_rounded
                      : Icons.auto_awesome_outlined,
                ),
                onPressed: () {
                  final next = !appearance.appleNowPlaying;
                  appearanceNotifier.setAppleNowPlaying(next);
                },
              ),
            if (!desktopPlayer || width >= 1000)
              Text(
                '正在播放',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            // Audio Quality Switcher Pill
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: StreamBuilder<SongPlayInfo?>(
                  stream: handler.playInfoStream,
                  initialData: handler.currentPlayInfo,
                  builder: (context, snap) {
                    final info = snap.data;
                    final label = (info != null && info.url.isNotEmpty)
                        ? info.qualityBadge
                        : audioQualityShortLabel(
                            NeteaseApiService().audioLevel,
                          );
                    return ActionChip(
                      avatar: Icon(
                        Icons.high_quality_rounded,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      label: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      shape: const StadiumBorder(),
                      onPressed: () => showAudioQualitySheet(context),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: '歌词动效',
              onPressed: () => appearance.appleNowPlaying
                  ? _appleSettings(context)
                  : showEffects(context),
              icon: const Icon(Icons.motion_photos_on_outlined),
            ),
            if (desktopPlayer)
              IconButton(
                tooltip: '全屏播放器',
                onPressed: () => playerKeys.onAction?.call(PlayerAction.screen),
                icon: const Icon(Icons.fullscreen_rounded),
              ),
            // Translation Toggle Pill (Persisted)
            FilterChip(
              label: const Text(
                '译',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              selected: appearance.showLyricTranslation,
              showCheckmark: false,
              shape: const StadiumBorder(),
              tooltip: appearance.showLyricTranslation ? '隐藏歌词翻译' : '显示歌词翻译',
              onSelected: (v) => appearanceNotifier.setShowLyricTranslation(v),
            ),
            if (DesktopLyricsService().showSettingsOption) ...[
              const SizedBox(width: 8),
              FilterChip(
                label: const Text(
                  '词',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                selected:
                    DesktopLyricsService().isSupported &&
                    appearance.desktopLyricsEnabled,
                showCheckmark: false,
                shape: const StadiumBorder(),
                tooltip: DesktopLyricsService().isSupported
                    ? '桌面歌词设置'
                    : '桌面歌词（当前桌面环境不可用）',
                onSelected: (_) => showDesktopLyricsSheet(context),
              ),
            ],
            const SizedBox(width: 8),
            if (media != null) SongMoreButton(song: media),
            if (media != null && !media.id.startsWith('file:')) ...[
              Builder(
                builder: (context) {
                  final liked = ref
                      .watch(likedSongsProvider)
                      .contains(media.id);
                  return IconButton.filledTonal(
                    tooltip: liked ? '取消喜欢' : '喜欢',
                    onPressed: () => ref
                        .read(likedSongsProvider.notifier)
                        .toggleLike(media.id),
                    icon: MotionFavoriteScale(
                      isLiked: liked,
                      child: Icon(
                        liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 19,
                        color: liked ? Colors.redAccent : null,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: '歌曲热评',
                onPressed: () => showSongCommentsSheet(
                  context,
                  songId: media.id,
                  songTitle: media.title,
                ),
                icon: const Icon(Icons.forum_outlined, size: 19),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: '获取音频直链',
                onPressed: () => showSongDirectLinkDialog(context, media),
                icon: const Icon(Icons.link_rounded, size: 19),
              ),
              const SizedBox(width: 8),
            ],
            if (media != null) ...[
              ReloadAudioButton(handler: handler, tonal: true, iconSize: 19),
              const SizedBox(width: 8),
            ],
            // Play Queue Button
            IconButton.filledTonal(
              tooltip: '播放列表',
              onPressed: () => showPlayQueueSheet(context),
              icon: const Icon(Icons.queue_music_rounded, size: 20),
            ),
          ],
        ),
      ),
    );
    // Desktop non-Apple mode always uses the refined full-bleed _EdgeCover
    // canvas (no duplicate bottom controls), keeping a single cohesive player bar.
    return _EdgeCover(
      media: media,
      toolbar: toolbar,
      handler: handler,
      lyrics: lyricsAsync,
      translate: appearance.showLyricTranslation,
    );
  }

  Widget _buildMobilePortraitPlayer({
    required bool edge,
    required BuildContext context,
    required ColorScheme cs,
    required AppearanceState appearance,
    required AppearanceNotifier appearanceNotifier,
    required MediaItem? media,
    required PlaybackState? playback,
    required AsyncValue<List<LyricLine>> lyricsAsync,
    required MikazsukiMusicHandler handler,
    required bool isPlaying,
    required double width,
  }) {
    final repeatMode = playback?.repeatMode ?? AudioServiceRepeatMode.all;
    final isShuffle = playback?.shuffleMode == AudioServiceShuffleMode.all;
    final liked =
        media != null && ref.watch(likedSongsProvider).contains(media.id);
    final coverSize = (width - 76).clamp(190.0, 300.0);

    final compact = width < 380;
    final motion = MotionTheme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: cs.brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: RepaintBoundary(
        child: SafeArea(
          minimum: EdgeInsets.only(
            bottom: (MediaQuery.sizeOf(context).height * .045).clamp(
              20.0,
              44.0,
            ),
          ),
          child: Column(
              children: [
                // Mobile header handle (interactive drag handled by MotionDragDismissContainer)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 10 : 12,
                    8,
                    compact ? 10 : 12,
                    4,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: cs.onSurfaceVariant.withAlpha(80),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      IconButtonTheme(
                        data: compact
                            ? IconButtonThemeData(
                                style: IconButton.styleFrom(
                                  minimumSize: const Size.square(40),
                                  padding: const EdgeInsets.all(8),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                              )
                            : IconButtonTheme.of(context),
                        child: Row(
                          children: [
                            Md3eGlassIconButton(
                              tooltip: '返回',
                              size: 40,
                              iconSize: 22,
                              iconColor: Colors.white,
                              onPressed: () {
                                if (context.canPop()) context.pop();
                              },
                              icon: Icons.keyboard_arrow_down_rounded,
                            ),
                            Expanded(
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: MobilePlayerTabs(
                                    immersive: true,
                                    controller: _mobilePageController,
                                    onSelect: _switchMobilePage,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: appearance.appleNowPlaying
                                  ? '关闭 Apple Music 沉浸效果'
                                  : '开启 Apple Music 沉浸效果',
                              isSelected: appearance.appleNowPlaying,
                              selectedIcon: const Icon(
                                Icons.auto_awesome_rounded,
                              ),
                              onPressed: () =>
                                  appearanceNotifier.setAppleNowPlaying(
                                    !appearance.appleNowPlaying,
                                  ),
                              icon: const Icon(Icons.auto_awesome_outlined),
                            ),
                            IconButton(
                              tooltip: '歌词动效',
                              onPressed: () => appearance.appleNowPlaying
                                  ? _appleSettings(context)
                                  : showEffects(context),
                              icon: const Icon(Icons.motion_photos_on_outlined),
                            ),
                            if (media != null)
                              SongMoreButton(song: media)
                            else
                              const SizedBox(width: 48),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

              // Main swipeable area: Cover <-> Full Lyrics
              Expanded(
                child: CoverLyricsPager(
                  key: const PageStorageKey('player-cover-lyrics'),
                  controller: _mobilePageController,
                  children: [
                    // Page 0: Cover & Track Info
                    Padding(
                      padding: edge
                          ? const EdgeInsets.symmetric(horizontal: 24)
                          : const EdgeInsets.fromLTRB(24, 16, 24, 6),
                      child: Column(
                        mainAxisAlignment: edge
                            ? MainAxisAlignment.end
                            : MainAxisAlignment.center,
                        crossAxisAlignment: edge
                            ? CrossAxisAlignment.start
                            : CrossAxisAlignment.center,
                        children: [
                          if (edge)
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _switchMobilePage(1),
                                child: const SizedBox.expand(),
                              ),
                            )
                          else
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: GestureDetector(
                                  onTap: () => _switchMobilePage(1),
                                  child: AnimatedSwitcher(
                                    duration: motion.coverCrossfade,
                                    switchInCurve: MotionCurves.coverCrossfade,
                                    switchOutCurve: MotionCurves.effectsFast,
                                    transitionBuilder: (child, animation) {
                                      if (motion.isReduced) return child;
                                      return FadeTransition(
                                        opacity: animation,
                                        child: ScaleTransition(
                                          scale: Tween<double>(
                                            begin: motion.isFluid ? 0.93 : 0.96,
                                            end: 1.0,
                                          ).animate(animation),
                                          child: child,
                                        ),
                                      );
                                    },
                                    child: Container(
                                      key: ValueKey(media?.id ?? 'none'),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(28),
                                        boxShadow: [
                                          BoxShadow(
                                            color: cs.shadow.withAlpha(55),
                                            blurRadius: 28,
                                            offset: const Offset(0, 14),
                                          ),
                                        ],
                                      ),
                                      child: AlbumLight(
                                        radius: 28,
                                        playing: isPlaying,
                                        child: CachedImage(
                                          imageUrl:
                                              media?.artUri?.toString() ?? '',
                                          width: coverSize,
                                          height: coverSize,
                                          borderRadius: 28,
                                          pWidth: 600,
                                          pHeight: 600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (!edge) const SizedBox(height: 14),
                          Text(
                            media?.title ?? '未在播放',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 6),
                          _ArtistLink(
                            song: media,
                            child: Text(
                              media?.artist ?? '请选择一首歌曲',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (edge && (media?.album ?? '').isNotEmpty)
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap:
                                  (media?.extras?['albumId'] as int? ?? 0) > 0
                                  ? () => openAlbum(
                                      context,
                                      media!.extras!['albumId'] as int,
                                    )
                                  : null,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 5,
                                ),
                                child: Text(
                                  media!.album!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          if (!edge && MediaQuery.sizeOf(context).height > 620)
                            GestureDetector(
                              onTap: () => _switchMobilePage(1),
                              child: Text(
                                '点击封面或左滑查看歌词',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant.withAlpha(150),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    // Isolate the lyric list from the horizontal pager's storage.
                    PageStorage(
                      bucket: _lyricStorage,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      media?.title ?? '歌词',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  FilterChip(
                                    label: const Text('译'),
                                    selected: appearance.showLyricTranslation,
                                    showCheckmark: false,
                                    onSelected: appearanceNotifier
                                        .setShowLyricTranslation,
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: _AutoScrollLyricsPanel(
                                edgeCover: edge,
                                immersive: appearance.appleNowPlaying,
                                appleStyle: appearance.appleNowPlaying,
                                lyricsAsync: lyricsAsync,
                                handler: handler,
                                showTranslation:
                                    appearance.showLyricTranslation,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Mobile Thumb-Zone Action Strip
              if (media != null && !media.id.startsWith('file:'))
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: width < 360 ? 4 : 20,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      IconButton(
                        tooltip: liked ? '取消喜欢' : '喜欢',
                        onPressed: () => ref
                            .read(likedSongsProvider.notifier)
                            .toggleLike(media.id),
                        icon: MotionFavoriteScale(
                          isLiked: liked,
                          child: Icon(
                            liked
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: liked ? Colors.redAccent : cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '歌曲热评',
                        onPressed: () => showSongCommentsSheet(
                          context,
                          songId: media.id,
                          songTitle: media.title,
                        ),
                        icon: Icon(
                          Icons.forum_outlined,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      ValueListenableBuilder<String>(
                        valueListenable: NeteaseApiService().audioLevelNotifier,
                        builder: (context, configuredLevel, _) =>
                            StreamBuilder<SongPlayInfo?>(
                              stream: handler.playInfoStream,
                              initialData: handler.currentPlayInfo,
                              builder: (context, snap) {
                                final level =
                                    (snap.data?.level.isNotEmpty ?? false)
                                    ? snap.data!.level
                                    : configuredLevel;
                                return MotionPressScale(
                                  pressedScale: 0.93,
                                  scene: MotionScene.buttonFeedback,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: cs.primaryContainer.withAlpha(150),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Material(
                                      color: Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: () =>
                                            showAudioQualitySheet(context),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          child: Text(
                                            audioQualityShortLabel(level),
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: cs.onPrimaryContainer,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                      ),
                      IconButton(
                        tooltip: '下载歌曲与歌词',
                        onPressed: () =>
                            startSongDownloadWithFeedback(context, media),
                        icon: Icon(
                          Icons.download_rounded,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      ReloadAudioButton(
                        handler: handler,
                        color: cs.onSurfaceVariant,
                      ),
                      if ((media.extras?['albumId'] as int? ?? 0) > 0)
                        IconButton(
                          tooltip: '查看专辑',
                          onPressed: () => openAlbum(
                            context,
                            media.extras!['albumId'] as int,
                          ),
                          icon: Icon(
                            Icons.album_outlined,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),

              // Mobile Seek Bar & Playback Controls Dock
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: width < 360 ? 4 : 16,
                  vertical: 4,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    KeyedSubtree(
                      key: _mobileSeekBarKey,
                      child: PlaybackSeekBar(
                        key: ValueKey(media?.id),
                        handler: handler,
                        fallback: media?.duration ?? Duration.zero,
                        mobile: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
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
                            color:
                                (handler.diceEnabled ||
                                    isShuffle ||
                                    repeatMode == AudioServiceRepeatMode.one)
                                ? cs.primary
                                : cs.onSurfaceVariant,
                          ),
                        ),
                        IconButton.filledTonal(
                          iconSize: 28,
                          onPressed: () => handler.skipToPrevious(),
                          icon: const Icon(Icons.skip_previous_rounded),
                        ),
                        SizedBox(
                          width: 68,
                          height: 58,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24),
                              ),
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: () => handler.toggle(),
                            child: Icon(
                              isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 32,
                            ),
                          ),
                        ),
                        IconButton.filledTonal(
                          iconSize: 28,
                          onPressed: () => handler.skipToNext(),
                          icon: const Icon(Icons.skip_next_rounded),
                        ),
                        IconButton(
                          tooltip: '播放列表',
                          onPressed: () => showPlayQueueSheet(context),
                          icon: Icon(
                            Icons.playlist_play_rounded,
                            size: 26,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhoneArtwork extends StatelessWidget {
  const _PhoneArtwork({
    required this.url,
    required this.landscape,
    required this.controller,
  });
  final String url;
  final bool landscape;
  final PageController controller;
  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: FractionallySizedBox(
              widthFactor: landscape ? .62 : 1,
              heightFactor: landscape ? 1 : .72,
              child: CachedImage(
                imageUrl: url,
                borderRadius: 0,
                pWidth: 900,
                pHeight: 900,
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: landscape ? Alignment.centerLeft : Alignment.topCenter,
                end: landscape ? Alignment.centerRight : Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.transparent,
                  const Color(0xeb11121a),
                  const Color(0xff11121a),
                  const Color(0xff11121a),
                ],
                stops: landscape
                    ? const [0, .31, .50, .61, 1]
                    : const [0, .31, .61, .71, 1],
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black87, Colors.transparent, Colors.black54],
                stops: [0, .29, 1],
              ),
            ),
          ),
          if (landscape)
            const ColoredBox(color: Colors.black38)
          else
            ListenableBuilder(
              listenable: controller,
              builder: (_, _) => ColoredBox(
                color: const Color(
                  0xff101219,
                ).withValues(alpha: .75 * _pageFraction(controller)),
              ),
            ),
        ],
      ),
    );
  }
}

double _pageFraction(PageController controller) =>
    controller.hasClients && controller.position.hasContentDimensions
    ? (controller.page ?? 0).clamp(0.0, 1.0)
    : 0;

class MobilePlayerTabs extends StatelessWidget {
  final PageController controller;
  final ValueChanged<int> onSelect;
  final bool immersive;
  const MobilePlayerTabs({
    super.key,
    required this.controller,
    required this.onSelect,
    required this.immersive,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final glassLevel = Md3eGlassScope.levelOf(context);
    final glassTint = Md3eGlassScope.tintOf(context);
    const outerRadius = BorderRadius.all(Radius.circular(21));
    const innerRadius = BorderRadius.all(Radius.circular(18));
    final blurSigma = switch (glassLevel) {
      LiquidGlassLevel.off => 0.0,
      LiquidGlassLevel.standard => ui.lerpDouble(8.0, 20.0, glassTint)!,
      LiquidGlassLevel.ultra => ui.lerpDouble(12.0, 28.0, glassTint)!,
    };

    Widget body = Material(
      type: MaterialType.canvas,
      color: immersive
          ? const Color(0xC812141B)
          : cs.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: ListenableBuilder(
          listenable: controller,
          builder: (_, _) {
            final progress = _pageFraction(controller);
            return Stack(
              children: [
                Positioned.fill(
                  child: Align(
                    alignment: AlignmentDirectional(progress * 2 - 1, 0),
                    child: FractionallySizedBox(
                      widthFactor: .5,
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: immersive
                              ? const Color(0x30FFFFFF)
                              : cs.safePrimaryFill,
                          borderRadius: innerRadius,
                          boxShadow: immersive
                              ? const [
                                  BoxShadow(
                                    color: Color(0x24000000),
                                    blurRadius: 6,
                                    offset: Offset(0, 1),
                                  ),
                                ]
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final i in [0, 1])
                      Semantics(
                        button: true,
                        selected: progress.round() == i,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onSelect(i),
                          child: SizedBox(
                            width: MediaQuery.sizeOf(context).width < 380
                                ? 54
                                : 64,
                            height: 36,
                            child: Center(
                              child: Text(
                                i == 0 ? '封面' : '歌词',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Color.lerp(
                                    immersive
                                        ? const Color(0xD9FFFFFF)
                                        : cs.onSurfaceVariant,
                                    immersive
                                        ? Colors.white
                                        : contrastingInk(cs.safePrimaryFill),
                                    i == 0 ? 1 - progress : progress,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );

    if (blurSigma > 0) {
      body = BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: blurSigma,
          sigmaY: blurSigma,
          tileMode: ui.TileMode.clamp,
        ),
        child: body,
      );
    }

    // Single outer ClipRRect + uniform 1px foreground rim avoids double-RRect
    // anti-aliasing fringing around the capsule perimeter.
    return RepaintBoundary(
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: outerRadius,
          border: Border.all(
            color: immersive
                ? Colors.white.withAlpha(30)
                : cs.outlineVariant.withAlpha(80),
            width: 1.0,
          ),
        ),
        child: ClipRRect(
          borderRadius: outerRadius,
          clipBehavior: Clip.antiAlias,
          child: body,
        ),
      ),
    );
  }
}

class _CoverAndControls extends StatelessWidget {
  final String songKey;
  final String mediaTitle;
  final String mediaArtist;
  final String artUrl;
  final Duration fallbackDuration;
  final bool isPlaying;
  final MikazsukiMusicHandler handler;

  final bool immersive;
  final bool backdrop;
  final bool showVolume;
  const _CoverAndControls({
    this.backdrop = false,
    this.immersive = false,
    this.showVolume = false,
    required this.songKey,
    required this.mediaTitle,
    required this.mediaArtist,
    required this.artUrl,
    required this.fallbackDuration,
    required this.isPlaying,
    required this.handler,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final renderVolume = showVolume && box.maxHeight >= 420;
        final coverSize = (box.maxHeight - (renderVolume ? 296 : 244)).clamp(
          0.0,
          immersive ? box.maxWidth * .91 : 260.0,
        );
        final showCover = !backdrop && coverSize >= 52;
        return SingleChildScrollView(
          clipBehavior: Clip.none,
          primary: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (showCover) ...[
                  AnimatedScale(
                    scale: isPlaying ? 1.0 : 0.94,
                    duration: const Duration(milliseconds: 360),
                    curve: Curves.easeOutBack,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 360),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(
                          scale: Tween<double>(
                            begin: 0.92,
                            end: 1.0,
                          ).animate(anim),
                          child: child,
                        ),
                      ),
                      child: Container(
                        key: ValueKey('cover_$songKey'),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(32),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(
                                immersive ? 72 : 40,
                              ),
                              blurRadius: isPlaying ? 34 : 20,
                              offset: const Offset(0, 14),
                            ),
                          ],
                        ),
                        child: AlbumLight(
                          reflectCover: !immersive && artUrl.isNotEmpty,
                          radius: 32,
                          playing: isPlaying,
                          child: CachedImage(
                            imageUrl: artUrl,
                            width: coverSize,
                            height: coverSize,
                            borderRadius: 32,
                            pWidth: 500,
                            pHeight: 500,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  child: Column(
                    key: ValueKey('meta_$songKey'),
                    children: [
                      Text(
                        mediaTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      _ArtistLink(
                        song: handler.mediaItem.value,
                        child: Text(
                          mediaArtist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: cs.onSurfaceVariant,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                PlaybackSeekBar(
                  key: ValueKey(songKey),
                  handler: handler,
                  fallback: fallbackDuration,
                  intensity: immersive ? 1 : .34,
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton.filledTonal(
                      tooltip: '上一首',
                      onPressed: () => handler.skipToPrevious(),
                      icon: const Icon(Icons.skip_previous_rounded, size: 26),
                    ),
                    const SizedBox(width: 16),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutBack,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(76, 56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              isPlaying ? 18 : 28,
                            ),
                          ),
                        ),
                        onPressed: () => handler.toggle(),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          transitionBuilder: (child, anim) => ScaleTransition(
                            scale: anim,
                            child: FadeTransition(opacity: anim, child: child),
                          ),
                          child: Icon(
                            isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            key: ValueKey(isPlaying),
                            size: 30,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    IconButton.filledTonal(
                      tooltip: '下一首',
                      onPressed: () => handler.skipToNext(),
                      icon: const Icon(Icons.skip_next_rounded, size: 26),
                    ),
                  ],
                ),
                if (renderVolume) ...[
                  const SizedBox(height: 14),
                  StreamBuilder<double>(
                    stream: handler.volumeStream,
                    initialData: handler.currentVolume,
                    builder: (context, volSnap) {
                      final vol = (volSnap.data ?? 80).clamp(0.0, 100.0);
                      return Row(
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: vol == 0 ? '取消静音' : '静音',
                            onPressed: () => handler.toggleMute(),
                            icon: Icon(
                              vol == 0
                                  ? Icons.volume_off_rounded
                                  : (vol < 50
                                        ? Icons.volume_down_rounded
                                        : Icons.volume_up_rounded),
                              size: 19,
                              color: Colors.white70,
                            ),
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 5,
                                ),
                                overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 12,
                                ),
                              ),
                              child: Slider(
                                value: vol,
                                min: 0,
                                max: 100,
                                onChanged: (v) => handler.setVolume(v),
                              ),
                            ),
                          ),
                          _LoopModeIconButton(handler: handler),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _EdgeCover extends StatelessWidget {
  const _EdgeCover({
    required this.media,
    required this.toolbar,
    required this.handler,
    required this.lyrics,
    required this.translate,
  });
  final MediaItem? media;
  final Widget toolbar;
  final MikazsukiMusicHandler handler;
  final AsyncValue<List<LyricLine>> lyrics;
  final bool translate;

  @override
  Widget build(BuildContext context) {
    final motion = MotionTheme.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final art = media?.artUri?.toString() ?? '';
    final albumId =
        int.tryParse(media?.extras?['albumId']?.toString() ?? '') ?? 0;
    final album = media?.album?.trim() ?? '';
    final artist = media?.artist?.trim() ?? '';
    final title = media?.title ?? '未在播放';
    const metaStyle = TextStyle(
      fontSize: 14,
      color: Colors.white70,
      fontWeight: FontWeight.w500,
    );
    final seed = Theme.of(context).colorScheme.primary;
    return Theme(
      data: _edgeCoverTheme(seed),
      child: Material(
        color: const Color(0xff101119),
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: AnimatedSwitcher(
                duration: motion.coverCrossfade,
                switchInCurve: MotionCurves.coverCrossfade,
                switchOutCurve: MotionCurves.effectsFast,
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [...previous, ?current],
                ),
                child: Stack(
                  key: ValueKey(art.isEmpty ? 'empty' : art),
                  fit: StackFit.expand,
                  children: [
                    if (art.isNotEmpty) ...[
                      Opacity(
                        opacity: .42,
                        child: ImageFiltered(
                          imageFilter: ui.ImageFilter.blur(
                            sigmaX: 64,
                            sigmaY: 64,
                            tileMode: ui.TileMode.clamp,
                          ),
                          child: CachedImage(
                            imageUrl: art,
                            borderRadius: 0,
                            pWidth: 180,
                            pHeight: 180,
                          ),
                        ),
                      ),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: .58,
                        child: ShaderMask(
                          blendMode: BlendMode.dstIn,
                          shaderCallback: (rect) => const LinearGradient(
                            colors: [
                              Colors.black,
                              Colors.black,
                              Color(0xe0000000),
                              Color(0x52000000),
                              Colors.transparent,
                            ],
                            stops: [0, .44, .62, .83, 1],
                          ).createShader(rect),
                          child: CachedImage(
                            imageUrl: art,
                            borderRadius: 0,
                            pWidth: 1200,
                            pHeight: 1200,
                          ),
                        ),
                      ),
                    ] else
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: const Alignment(-0.45, -0.15),
                            radius: 1.15,
                            colors: [
                              seed.withAlpha(90),
                              const Color(0xff101119),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Top & bottom contrast scrims so toolbar pills remain crisp on
            // bright covers and the bottom player bar blends effortlessly.
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xdc000000),
                    Color(0x88000000),
                    Colors.transparent,
                    Colors.transparent,
                    Color(0x8a000000),
                  ],
                  stops: [0, .10, .26, .76, 1],
                ),
              ),
            ),
            Column(
              children: [
                toolbar,
                Expanded(
                  child: Row(
                    children: [
                      const Spacer(),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            0,
                            0,
                            24,
                            12 + bottomInset,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  30,
                                  10,
                                  8,
                                  8,
                                ),
                                child: AnimatedSwitcher(
                                  duration: motion.coverCrossfade,
                                  switchInCurve: MotionCurves.coverCrossfade,
                                  switchOutCurve: MotionCurves.effectsFast,
                                  layoutBuilder: (current, previous) => Stack(
                                    alignment: Alignment.centerLeft,
                                    children: [...previous, ?current],
                                  ),
                                  child: Column(
                                    key: ValueKey(media?.id ?? 'none'),
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Tooltip(
                                        message: title,
                                        child: Text(
                                          title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 28,
                                            height: 1.28,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.3,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          if (artist.isNotEmpty)
                                            Flexible(
                                              child: _ArtistLink(
                                                song: media,
                                                child: Text(
                                                  artist,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: metaStyle,
                                                ),
                                              ),
                                            ),
                                          if (artist.isNotEmpty &&
                                              album.isNotEmpty)
                                            const Padding(
                                              padding: EdgeInsets.symmetric(
                                                horizontal: 10,
                                              ),
                                              child:
                                                  Text('·', style: metaStyle),
                                            ),
                                          if (album.isNotEmpty)
                                            Flexible(
                                              child: Tooltip(
                                                message: '专辑 · $album',
                                                child: InkWell(
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  onTap: albumId > 0
                                                      ? () => openAlbum(
                                                          context,
                                                          albumId,
                                                        )
                                                      : null,
                                                  child: Text(
                                                    '专辑  $album',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: metaStyle,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Expanded(
                                child: _AutoScrollLyricsPanel(
                                  edgeCover: true,
                                  lyricsAsync: lyrics,
                                  handler: handler,
                                  showTranslation: translate,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AutoScrollLyricsPanel extends ConsumerStatefulWidget {
  final AsyncValue<List<LyricLine>> lyricsAsync;
  final MikazsukiMusicHandler handler;
  final bool showTranslation;

  final bool immersive;
  final bool edgeCover;
  final bool appleStyle;
  const _AutoScrollLyricsPanel({
    this.edgeCover = false,
    this.immersive = false,
    this.appleStyle = false,
    required this.lyricsAsync,
    required this.handler,
    required this.showTranslation,
  });

  @override
  ConsumerState<_AutoScrollLyricsPanel> createState() =>
      _AutoScrollLyricsPanelState();
}

class _AutoScrollLyricsPanelState
    extends ConsumerState<_AutoScrollLyricsPanel> {
  final _scroll = ItemScrollController();
  int _lastActiveIndex = -1;
  bool _userDragging = false;
  Timer? _resumeTimer;
  List<LyricLine>? _lines;
  Stream<int>? _indices;

  @override
  void dispose() {
    _resumeTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _AutoScrollLyricsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showTranslation != widget.showTranslation ||
        oldWidget.immersive != widget.immersive ||
        oldWidget.edgeCover != widget.edgeCover) {
      _lastActiveIndex = -1;
    }
  }

  AppleOptions _options = const AppleOptions();
  Duration _offset = Duration.zero;
  double get _alignment => widget.appleStyle
      ? (_options.enabled(AppleOption.alignment) ? .42 : .23)
      : widget.immersive
      ? .40
      : .32;

  // A real leading item lets the list center the first cue without putting
  // padding inside the cue itself.
  int get _leading => widget.appleStyle ? 1 : 0;

  void _scrollToActive(int index) {
    if (_userDragging || index < 0 || index == _lastActiveIndex) return;
    final previous = _lastActiveIndex;
    _lastActiveIndex = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _userDragging ||
          !_scroll.isAttached ||
          index != _lastActiveIndex ||
          index >= (_lines?.length ?? 0)) {
        return;
      }
      final motion = MotionTheme.maybeOf(context);
      if (previous < 0 ||
          (previous - index).abs() > 5 ||
          !motion.lyricsTransitionEnabled ||
          motion.isReduced) {
        _scroll.jumpTo(index: index + _leading, alignment: _alignment);
      } else {
        final scrollMode = _options[AppleOption.scroll];
        final isSingleStep = (previous - index).abs() == 1;
        _scroll.scrollTo(
          index: index + _leading,
          alignment: _alignment,
          duration: Duration(
            milliseconds: widget.appleStyle
                ? (isSingleStep ? 540 : 400)
                : (isSingleStep ? 420 : 300),
          ),
          curve: widget.appleStyle && scrollMode != 0
              ? const Cubic(.22, .88, .32, 1.04)
              : MotionCurves.lyricsScroll,
        );
      }
    });
  }

  bool _handleScroll(ScrollNotification event) {
    if (event.metrics.axis != Axis.vertical) return false;
    if ((event is ScrollStartNotification && event.dragDetails != null) ||
        (event is ScrollUpdateNotification && event.dragDetails != null) ||
        (event is UserScrollNotification &&
            event.direction != ScrollDirection.idle)) {
      _resumeTimer?.cancel();
      if (!_userDragging) setState(() => _userDragging = true);
    }
    if (event is ScrollEndNotification && _userDragging) {
      _resumeTimer?.cancel();
      _resumeTimer = Timer(const Duration(seconds: 3), () {
        if (!mounted) return;
        setState(() {
          _userDragging = false;
          _lastActiveIndex = -1;
        });
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final large = widget.immersive;
    final opts = widget.appleStyle
        ? ref.watch(appleOptionsProvider)
        : const AppleOptions();
    final offset = widget.appleStyle
        ? opts.offsetFor(ref.watch(mediaItemProvider).value?.id)
        : Duration.zero;
    if (offset != _offset ||
        _options[AppleOption.alignment] != opts[AppleOption.alignment] ||
        _options[AppleOption.roman] != opts[AppleOption.roman] ||
        _options[AppleOption.originalSize] != opts[AppleOption.originalSize] ||
        _options[AppleOption.translationSize] !=
            opts[AppleOption.translationSize] ||
        _options[AppleOption.romanSize] != opts[AppleOption.romanSize] ||
        _options.family != opts.family) {
      _lastActiveIndex = -1;
      if (offset != _offset) _lines = null;
      _offset = offset;
    }
    _options = opts;
    final base = large
        ? (MediaQuery.sizeOf(context).width * .022).clamp(22.0, 38.0)
        : widget.edgeCover
        ? (MediaQuery.sizeOf(context).width * .0175).clamp(17.0, 25.0)
        : 17.0;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final fadeEdges = large || widget.edgeCover || !desktopPlayer;
    return ListenableBuilder(
      listenable: playerKeys,
      builder: (_, _) => Container(
        decoration: large || widget.edgeCover
            ? null
            : BoxDecoration(
                color: cs.surfaceContainerLow.withAlpha(
                  desktopPlayer ? 80 : 180,
                ),
                borderRadius: BorderRadius.circular(28),
              ),
        padding: EdgeInsets.symmetric(
          horizontal: 0,
          vertical: fadeEdges ? 0 : 14,
        ),
        child: widget.lyricsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(
            child: Text('暂无歌词', style: TextStyle(color: cs.onSurfaceVariant)),
          ),
          data: (lyrics) {
            if (lyrics.isEmpty) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '纯音乐或暂无歌词',
                      style: TextStyle(
                        color: cs.onSurfaceVariant,
                        fontSize: 15,
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('重新加载'),
                      onPressed: () => ref.invalidate(getMediaLyricProvider),
                    ),
                  ],
                ),
              );
            }
            final initial = lyricIndexAt(
              lyrics,
              widget.handler.currentPosition + offset,
            );
            if (!identical(_lines, lyrics)) {
              _lines = lyrics;
              _resumeTimer?.cancel();
              _userDragging = false;
              _lastActiveIndex = initial;
              _indices = widget.handler.positionStream
                  .map((pos) => lyricIndexAt(lyrics, pos + offset))
                  .distinct();
            }
            return StreamBuilder<int>(
              key: ValueKey((lyrics, offset)),
              stream: _indices,
              initialData: initial,
              builder: (context, snap) {
                final activeIdx = snap.data ?? 0;
                _scrollToActive(activeIdx);

                final screenW = MediaQuery.sizeOf(context).width;
                // Keep generous horizontal bleed padding INSIDE the viewport
                // and ShaderMask so active lyric shadows and karaoke leading
                // bloom never hit a hard vertical clip edge on left or right.
                final hBleed = large
                    ? (screenW < 600 ? 20.0 : (base * 1.45).clamp(36.0, 56.0))
                    : widget.edgeCover
                    ? (screenW < 600 ? 18.0 : (base * 1.3).clamp(24.0, 42.0))
                    : 18.0;

                Widget listView = ScrollablePositionedList.builder(
                  itemScrollController: _scroll,
                  initialScrollIndex: activeIdx + _leading,
                  initialAlignment: _alignment,
                  addAutomaticKeepAlives: false,
                  itemCount: lyrics.length + _leading,
                  // The indexed list already offsets the first item by
                  // initialAlignment. Top padding would hide it on phones.
                  padding: EdgeInsets.fromLTRB(
                    hBleed,
                    0,
                    hBleed,
                    MediaQuery.sizeOf(context).height *
                        (widget.appleStyle ? .78 : .45),
                  ),
                  itemBuilder: (context, slot) {
                      if (slot < _leading) {
                        return SizedBox(
                          height: MediaQuery.sizeOf(context).height * .45,
                        );
                      }
                      final index = slot - _leading;
                      final line = lyrics[index];
                      final active = index == activeIdx;
                      final hasTrans =
                          widget.showTranslation &&
                          (line.translation?.trim().isNotEmpty ?? false);

                      final apple = widget.appleStyle;
                      final words =
                          apple && active && opts.enabled(AppleOption.karaoke);
                      final roman = apple && opts.enabled(AppleOption.roman)
                          ? line.roman
                          : null;
                      final next = index + 1 < lyrics.length
                          ? lyrics[index + 1].timestamp
                          : widget.handler.currentDuration;
                      final timedRoman =
                          words &&
                              roman != null &&
                              opts.enabled(AppleOption.romanSweep)
                          ? line.highlightCue(next, romanized: true)
                          : null;
                      Widget sweep(LyricLine cue, {bool romanized = false}) =>
                          AppleWords(
                            key: ValueKey((line, romanized)),
                            line: cue,
                            positions: widget.handler.positionStream,
                            initial: widget.handler.currentPosition,
                            offset: offset,
                            glow: playerKeys.lights.contains(PlayerGlow.lyric),
                          );
                      final motion = LyricMotion(
                        options: apple ? opts : null,
                        roman: roman,
                        romanContent: timedRoman == null
                            ? null
                            : sweep(timedRoman, romanized: true),
                        content: words ? sweep(line.highlightCue(next)) : null,
                        active: active,
                        large: large,
                        base: base,
                        appleStyle: apple,
                        browsing: _userDragging,
                        distance: (index - activeIdx).abs(),
                        effects: reduced ? const {} : playerKeys.effects,
                        text: line.text,
                        translation: hasTrans ? line.translation : null,
                        onTap: () {
                          _resumeTimer?.cancel();
                          if (_userDragging) {
                            setState(() => _userDragging = false);
                          }
                          _lastActiveIndex = -1;
                          widget.handler.seek(
                            line.timestamp > offset
                                ? line.timestamp - offset
                                : Duration.zero,
                          );
                          _scrollToActive(index);
                        },
                      );
                      if (!apple || opts[AppleOption.scroll] != 2) return motion;
                      final distance = (index - activeIdx).clamp(-4, 5);
                      final freezeWave = reduced || _userDragging;
                      return TweenAnimationBuilder<double>(
                        tween: Tween(
                          begin: distance.toDouble(),
                          end: distance.toDouble(),
                        ),
                        duration: freezeWave
                            ? Duration.zero
                            : Duration(
                                milliseconds: 300 + distance.abs() * 72,
                              ),
                        curve: const Cubic(.22, .90, .30, 1.03),
                        builder: (_, v, child) => Transform.translate(
                          offset: freezeWave
                              ? Offset.zero
                              : Offset(0, (v - distance) * base * .72),
                          child: child,
                        ),
                        child: motion,
                      );
                    },
                  );
                if (fadeEdges) {
                  listView = ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (rect) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.0, 0.14, 0.86, 1.0],
                      colors: [
                        Colors.transparent,
                        Colors.black,
                        Colors.black,
                        Colors.transparent,
                      ],
                    ).createShader(rect),
                    child: listView,
                  );
                }
                return NotificationListener<ScrollNotification>(
                  onNotification: _handleScroll,
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: listView,
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class LyricMotion extends StatefulWidget {
  static final _secondVoice = RegExp(
    r'^\s*(?:女声?|女|F|B|v2|Female)\s*[:：]',
    caseSensitive: false,
  );
  static final _harmony = RegExp(r'^\s*(?:和声[:：]|[（(].+[）)]\s*$)');
  final AppleOptions? options;
  final Widget? content, romanContent;
  final String? roman;
  final bool active, large, appleStyle, browsing;
  final int distance;
  final double base;
  final Set<LyricEffect> effects;
  final String text;
  final String? translation;
  final VoidCallback onTap;
  const LyricMotion({
    super.key,
    this.options,
    this.content,
    this.romanContent,
    this.roman,
    required this.active,
    required this.large,
    this.appleStyle = false,
    this.distance = 0,
    this.browsing = false,
    required this.base,
    required this.effects,
    required this.text,
    this.translation,
    required this.onTap,
  });

  @override
  State<LyricMotion> createState() => _LyricMotionState();
}

class _LyricMotionState extends State<LyricMotion> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final options = widget.options;
    final active = widget.active;
    final large = widget.large;
    final appleStyle = widget.appleStyle;
    final browsing = widget.browsing;
    final distance = widget.distance;
    final base = widget.base;
    final effects = widget.effects;
    final text = widget.text;
    final translation = widget.translation;
    final roman = widget.roman;

    final second =
        options?.enabled(AppleOption.duet) == true &&
        LyricMotion._secondVoice.hasMatch(text);
    final sizeKey = second
        ? AppleOption.duetSize
        : LyricMotion._harmony.hasMatch(text)
        ? AppleOption.backgroundSize
        : AppleOption.originalSize;
    final zoom = effects.contains(LyricEffect.zoom);
    final fade = effects.contains(LyricEffect.fade);
    final rise = effects.contains(LyricEffect.rise);
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MotionTheme.of(context).isReduced;
    final duration = effects.isEmpty || reduced
        ? Duration.zero
        : Duration(milliseconds: fade && active ? 560 : 420);
    // Browsing or hovering removes depth blur for effortless reading & seek.
    final depth =
        appleStyle &&
        !browsing &&
        !_hovered &&
        (options?.enabled(AppleOption.depth) ?? true);
    final targetBlurSigma = depth && !active && distance > 0
        ? (base / 26).clamp(.80, 1.35) *
              switch (distance) {
                1 => 1.65,
                2 => 2.85,
                3 => 3.90,
                _ => 4.75,
              }
        : 0.0;
    final inactiveColor = appleStyle
        ? Colors.white.withValues(
            alpha: _hovered
                ? .78
                : !depth
                ? .44
                : switch (distance) {
                    0 || 1 => .40,
                    2 => .29,
                    3 => .22,
                    _ => .17,
                  },
          )
        : (large
              ? Colors.white54
              : cs.onSurfaceVariant.withAlpha(fade ? 145 : 180));
    final activeColor = appleStyle
        ? Colors.white
        : (large || !desktopPlayer
              ? (cs.surface.a == 0 ? cs.primary : cs.accentInk)
              : Color.lerp(cs.onSurface, cs.primary, .32));

    Future<void> copy() async {
      await Clipboard.setData(
        ClipboardData(text: [text, ?translation, ?roman].join('\n')),
      );
      if (context.mounted) {
        showMd3eGlassToast(
          context,
          '已复制歌词',
          icon: Icons.copy_rounded,
          duration: const Duration(seconds: 1),
        );
      }
    }

    return MouseRegion(
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: InkWell(
        onTap: widget.onTap,
        onSecondaryTap: copy,
        onLongPress: copy,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: EdgeInsets.symmetric(
            vertical: large ? 17 : 12,
            horizontal: 12,
          ),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: targetBlurSigma, end: targetBlurSigma),
            duration: (reduced || browsing || effects.isEmpty)
                ? Duration.zero
                : const Duration(milliseconds: 420),
            curve: MotionCurves.effects,
            builder: (_, animatedBlur, innerChild) {
              final effectiveBlur = browsing ? 0.0 : animatedBlur;
              final sigma = effectiveBlur.clamp(0.01, 20.0);
              return ImageFiltered(
                enabled: effectiveBlur > 0.12,
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: sigma,
                  sigmaY: sigma,
                  tileMode: ui.TileMode.decal,
                ),
                child: innerChild,
              );
            },
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: active ? 1.0 : 0.0, end: active ? 1.0 : 0.0),
              duration: duration,
              curve: Curves.easeOutCubic,
              builder: (_, v, child) {
                final brightness = fade
                    ? v * v
                    : (active ? 1.0 : 0.0);
                return Transform.translate(
                  offset: Offset(0, rise ? 3 - 6 * v : 0),
                  child: Transform.scale(
                    alignment: second
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    scale: zoom
                        ? (appleStyle ? 0.94 + .06 * v : 0.92 + .08 * v)
                        : (appleStyle ? 0.97 + .03 * v : 1.0),
                    child: DefaultTextStyle(
                      textAlign: second ? TextAlign.right : TextAlign.start,
                      style: TextStyle(
                        fontFamily: options == null
                            ? 'NotoSansSC'
                            : options.family,
                        fontFamilyFallback: options?[AppleOption.font] == 6
                            ? options!.fonts.skip(1).toList()
                            : null,
                        height: 1.38,
                        fontSize:
                            base *
                            (zoom ? 1.09 : 1) *
                            (options?.scale(sizeKey) ?? 1),
                        shadows:
                            playerKeys.lights.contains(PlayerGlow.lyric) &&
                                brightness > 0
                            ? [
                                Shadow(
                                  color: playerLight(context).withAlpha(
                                    ((large || !desktopPlayer ? 160 : 56) *
                                            brightness)
                                        .round(),
                                  ),
                                  blurRadius: base * .70,
                                ),
                                if (large || !desktopPlayer)
                                  Shadow(
                                    color: cs.primary.withAlpha(
                                      (90 * brightness).round(),
                                    ),
                                    blurRadius: base * .23,
                                  ),
                              ]
                            : null,
                        fontWeight:
                            large &&
                                (options?.enabled(AppleOption.bold) ?? true)
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: Color.lerp(
                          inactiveColor,
                          activeColor,
                          brightness,
                        ),
                      ),
                      child: child!,
                    ),
                  ),
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  widget.content ?? Text(text),
                  if (roman != null)
                    DefaultTextStyle.merge(
                      child: widget.romanContent ?? Text(roman),
                      style: TextStyle(
                        fontSize:
                            base *
                            (options?.scale(AppleOption.romanSize) ?? .76),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  if (translation != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      translation,
                      style: TextStyle(
                        // Translations have line cues only. Never inherit the
                        // active word's brightness or glow.
                        color: appleStyle && distance > 0
                            ? inactiveColor.withValues(
                                alpha: inactiveColor.a * .86,
                              )
                            : options != null || appleStyle || large
                            ? Colors.white60
                            : cs.onSurfaceVariant.withAlpha(165),
                        shadows: const [],
                        fontSize:
                            base *
                            (options?.scale(AppleOption.translationSize) ??
                                .77),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ArtistLink extends StatelessWidget {
  final MediaItem? song;
  final Widget child;
  const _ArtistLink({required this.song, required this.child});
  @override
  Widget build(BuildContext context) {
    final s = song;
    if (s == null || s.id.startsWith('file:')) return child;
    return Tooltip(
      message: '查看歌手',
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => openArtist(context, s),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: child),
            const Icon(Icons.chevron_right_rounded, size: 16),
          ],
        ),
      ),
    );
  }
}

class _LoopModeIconButton extends StatefulWidget {
  final MikazsukiMusicHandler handler;

  const _LoopModeIconButton({required this.handler});

  @override
  State<_LoopModeIconButton> createState() => _LoopModeIconButtonState();
}

class _LoopModeIconButtonState extends State<_LoopModeIconButton> {
  late Stream<PlaybackState> _modeStream;

  @override
  void initState() {
    super.initState();
    _modeStream = _buildModeStream(widget.handler);
  }

  @override
  void didUpdateWidget(covariant _LoopModeIconButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.handler, widget.handler)) {
      _modeStream = _buildModeStream(widget.handler);
    }
  }

  static Stream<PlaybackState> _buildModeStream(MikazsukiMusicHandler h) {
    bool lastDice = h.diceEnabled;
    return h.playbackState.distinct((a, b) {
      final curDice = h.diceEnabled;
      final same =
          a.repeatMode == b.repeatMode &&
          a.shuffleMode == b.shuffleMode &&
          curDice == lastDice;
      lastDice = curDice;
      return same;
    });
  }

  @override
  Widget build(BuildContext context) {
    final handler = widget.handler;
    return StreamBuilder<PlaybackState>(
      stream: _modeStream,
      initialData: handler.playbackState.value,
      builder: (context, pbSnap) {
        final pb = pbSnap.data;
        final isShuffle = pb?.shuffleMode == AudioServiceShuffleMode.all;
        final repeatMode = pb?.repeatMode ?? AudioServiceRepeatMode.all;
        return IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: handler.diceEnabled
              ? '骰子模式'
              : isShuffle
              ? '随机播放'
              : (repeatMode == AudioServiceRepeatMode.one ? '单曲循环' : '列表循环'),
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
            color: Colors.white70,
          ),
        );
      },
    );
  }
}
