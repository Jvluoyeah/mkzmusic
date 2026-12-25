import '../common/player_keys.dart' show desktopPlayer;
import 'package:mikazsukis_playlist/pages/home/home_page.dart';
import 'package:mikazsukis_playlist/pages/home/today/today_page.dart';
import 'package:mikazsukis_playlist/pages/login/login_page.dart';
import 'package:mikazsukis_playlist/pages/mv/mv_page.dart';
import 'package:mikazsukis_playlist/pages/play/desktop_play_page.dart';
import 'package:mikazsukis_playlist/pages/playlist/playlist_page.dart';
import 'package:mikazsukis_playlist/pages/search/search_page.dart';
import 'package:mikazsukis_playlist/pages/setting/setting_page.dart';
import 'package:mikazsukis_playlist/pages/together/together_page.dart';
import 'package:mikazsukis_playlist/pages/user/user_page.dart';
import 'package:mikazsukis_playlist/core/motion/motion.dart';
import 'package:mikazsukis_playlist/router/app_router.dart';
import 'package:mikazsukis_playlist/splash.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class AppPages {
  static final shellRouter = [
    GoRoute(
      path: AppRouter.home,
      pageBuilder: (context, state) => _buildFadeScaleTransition(
        state: state,
        child: const HomePage(),
      ),
    ),
    GoRoute(
      path: AppRouter.search,
      pageBuilder: (context, state) => _buildFadeScaleTransition(
        state: state,
        child: SearchPage(initialQuery: state.extra as String?),
      ),
    ),
    GoRoute(
      path: AppRouter.today,
      pageBuilder: (context, state) => _buildFadeScaleTransition(
        state: state,
        child: const TodayPage(),
      ),
    ),
    if (desktopPlayer) _player,
    GoRoute(
      path: AppRouter.playlist,
      pageBuilder: (context, state) => _buildFadeScaleTransition(
        state: state,
        child: PlaylistPage(state.extra as int),
      ),
    ),
    GoRoute(
      path: AppRouter.user,
      pageBuilder: (context, state) => _buildFadeScaleTransition(
        state: state,
        child: const UserPage(),
      ),
    ),
    GoRoute(
      path: AppRouter.setting,
      pageBuilder: (context, state) => _buildFadeScaleTransition(
        state: state,
        child: const SettingPage(),
      ),
    ),
    GoRoute(
      path: AppRouter.together,
      pageBuilder: (context, state) => _buildFadeScaleTransition(
        state: state,
        child: const TogetherPage(),
      ),
    ),
  ];

  static final _player = GoRoute(
    path: AppRouter.play,
    pageBuilder: (context, state) => buildPageWithSlideUpTransition(
      state: state,
      child: const DesktopPlayPage(),
    ),
  );

  static final rootRouter = [
    if (!desktopPlayer) _player,
    GoRoute(path: AppRouter.login, builder: (c, s) => const LoginPage()),
    GoRoute(path: AppRouter.splash, builder: (c, s) => const SplashPage()),
    GoRoute(path: AppRouter.mv, builder: (c, s) => MvPage(s.extra as int)),
  ];

  /// Strictly non-overlapping Material 3 Fade-Through transition:
  /// Outgoing page fades completely to 0.0 during the first 35% of the transition,
  /// and the incoming page only starts fading & rising in during the remaining 65%.
  static Page<dynamic> _buildFadeScaleTransition({
    required GoRouterState state,
    required Widget child,
  }) {
    final settings = MotionNotifier.current;
    final reduced = settings.reduceMotion == ReduceMotionMode.on;
    final dur = MotionPresets.scaleDuration(
      MotionPresets.pageTransition,
      speedScale: settings.speedScale,
      reduceMotion: reduced,
      allowZeroWhenReduced: true,
    );
    return CustomTransitionPage(
      key: state.pageKey,
      child: child,
      transitionDuration: dur,
      reverseTransitionDuration: dur,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final motion = MotionTheme.of(context);
        if (motion.isReduced) return child;
        final primaryFade = CurvedAnimation(
          parent: animation,
          curve: const Interval(0.35, 1.0, curve: MotionCurves.effects),
          reverseCurve: const Interval(0.65, 1.0, curve: MotionCurves.effectsFast),
        );
        final primarySpatial = CurvedAnimation(
          parent: animation,
          curve: Interval(0.32, 1.0, curve: motion.spring(MotionScene.navSwitch)),
          reverseCurve: const Interval(0.65, 1.0, curve: MotionCurves.effectsFast),
        );
        final secondaryFade = CurvedAnimation(
          parent: secondaryAnimation,
          curve: const Interval(0.0, 0.35, curve: MotionCurves.effectsFast),
          reverseCurve: const Interval(0.0, 0.65, curve: MotionCurves.effects),
        );
        return FadeTransition(
          opacity: Tween<double>(begin: 1.0, end: 0.0).animate(secondaryFade),
          child: FadeTransition(
            opacity: primaryFade,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: Offset(0, motion.isFluid ? 0.032 : 0.022),
                end: Offset.zero,
              ).animate(primarySpatial),
              child: child,
            ),
          ),
        );
      },
    );
  }

  // The mobile player slides over the intact shell with spring physics and
  // supports interactive vertical drag-to-dismiss; desktop uses a clean
  // spring scale + fade transition so immersive mode never clips across chrome.
  static Page<dynamic> buildPageWithSlideUpTransition({
    required GoRouterState state,
    required Widget child,
  }) {
    final settings = MotionNotifier.current;
    final reduced = settings.reduceMotion == ReduceMotionMode.on;
    final baseForward = desktopPlayer
        ? MotionPresets.playerDesktopTransition
        : MotionPresets.playerMobileTransition;
    final baseReverse = Duration(
      milliseconds: (baseForward.inMilliseconds * 0.82).round(),
    );
    return CustomTransitionPage(
      key: state.pageKey,
      child: child,
      transitionDuration: MotionPresets.scaleDuration(
        baseForward,
        speedScale: settings.speedScale,
        reduceMotion: reduced,
        allowZeroWhenReduced: true,
      ),
      reverseTransitionDuration: MotionPresets.scaleDuration(
        baseReverse,
        speedScale: settings.speedScale,
        reduceMotion: reduced,
        allowZeroWhenReduced: true,
      ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final motion = MotionTheme.of(context);
        if (motion.isReduced) return child;
        final expandSpring = motion.spring(MotionScene.playerExpand);
        if (desktopPlayer) {
          final fade = CurvedAnimation(
            parent: animation,
            curve: MotionCurves.effects,
            reverseCurve: MotionCurves.effectsFast,
          );
          final scale = CurvedAnimation(
            parent: animation,
            curve: expandSpring,
            reverseCurve: MotionCurves.effectsFast,
          );
          return FadeTransition(
            opacity: fade,
            child: ScaleTransition(
              scale: Tween<double>(
                begin: motion.isFluid ? 0.945 : 0.965,
                end: 1.0,
              ).animate(scale),
              child: child,
            ),
          );
        }
        final slide = CurvedAnimation(
          parent: animation,
          curve: expandSpring,
          reverseCurve: MotionCurves.effects,
        );
        final fade = CurvedAnimation(
          parent: animation,
          curve: const Interval(0.0, 0.55, curve: MotionCurves.effects),
          reverseCurve: MotionCurves.effectsFast,
        );
        return FadeTransition(
          opacity: fade,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(slide),
            child: child,
          ),
        );
      },
    );
  }
}
