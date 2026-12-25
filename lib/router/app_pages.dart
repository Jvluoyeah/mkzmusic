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
    final base = settings.style == MotionStyle.fluid
        ? const Duration(milliseconds: 440)
        : MotionPresets.pageTransition;
    final dur = MotionPresets.scaleDuration(
      base,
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
          curve: const Interval(0.22, 0.72, curve: MotionCurves.effects),
          reverseCurve: const Interval(0.55, 1.0, curve: MotionCurves.effectsFast),
        );
        final primarySpatial = CurvedAnimation(
          parent: animation,
          curve: Interval(0.16, 1.0, curve: motion.spring(MotionScene.cardExpand)),
          reverseCurve: const Interval(0.55, 1.0, curve: MotionCurves.effectsFast),
        );
        final secondaryFade = CurvedAnimation(
          parent: secondaryAnimation,
          curve: const Interval(0.0, 0.34, curve: MotionCurves.effectsFast),
          reverseCurve: const Interval(0.0, 0.55, curve: MotionCurves.effects),
        );
        final secondaryScale = CurvedAnimation(
          parent: secondaryAnimation,
          curve: MotionCurves.effects,
        );
        return FadeTransition(
          opacity: Tween<double>(begin: 1.0, end: 0.0).animate(secondaryFade),
          child: ScaleTransition(
            scale: Tween<double>(
              begin: 1.0,
              end: motion.isFluid ? 0.972 : 0.986,
            ).animate(secondaryScale),
            child: FadeTransition(
              opacity: primaryFade,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: Offset(0, motion.isFluid ? 0.055 : 0.032),
                  end: Offset.zero,
                ).animate(primarySpatial),
                child: ScaleTransition(
                  scale: Tween<double>(
                    begin: motion.isFluid ? 0.968 : 0.985,
                    end: 1.0,
                  ).animate(primarySpatial),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // The mobile player rises with spring physics and supports interactive
  // vertical drag-to-dismiss; desktop rises smoothly with spring scale +
  // vertical lift and fast initial opacity so it never ghosts over home cards.
  static Page<dynamic> buildPageWithSlideUpTransition({
    required GoRouterState state,
    required Widget child,
  }) {
    final settings = MotionNotifier.current;
    final reduced = settings.reduceMotion == ReduceMotionMode.on;
    final isFluid = settings.style == MotionStyle.fluid;
    final baseForward = desktopPlayer
        ? (isFluid
              ? const Duration(milliseconds: 540)
              : MotionPresets.playerDesktopTransition)
        : (isFluid
              ? const Duration(milliseconds: 560)
              : MotionPresets.playerMobileTransition);
    final baseReverse = Duration(
      milliseconds: (baseForward.inMilliseconds * 0.84).round(),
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
          // Fast opacity ramp in first 32% prevents muddy ghost crossfades
          // while letting the spring rise + scale carry the full tactile arc.
          final fade = CurvedAnimation(
            parent: animation,
            curve: const Interval(0.0, 0.32, curve: MotionCurves.effects),
            reverseCurve: const Interval(0.55, 1.0, curve: MotionCurves.effectsFast),
          );
          final spatial = CurvedAnimation(
            parent: animation,
            curve: expandSpring,
            reverseCurve: MotionCurves.effects,
          );
          return FadeTransition(
            opacity: fade,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: Offset(0, motion.isFluid ? 0.085 : 0.055),
                end: Offset.zero,
              ).animate(spatial),
              child: ScaleTransition(
                scale: Tween<double>(
                  begin: motion.isFluid ? 0.92 : 0.948,
                  end: 1.0,
                ).animate(spatial),
                child: child,
              ),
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
          curve: const Interval(0.0, 0.30, curve: MotionCurves.effects),
          reverseCurve: const Interval(0.60, 1.0, curve: MotionCurves.effectsFast),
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
