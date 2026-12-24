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
import 'package:mikazsukis_playlist/router/app_router.dart';
import 'package:mikazsukis_playlist/splash.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';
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
    return CustomTransitionPage(
      key: state.pageKey,
      child: child,
      transitionDuration: const Duration(milliseconds: 240),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final primaryFade = CurvedAnimation(
          parent: animation,
          curve: Interval(0.35, 1.0, curve: Md3eMotion.effectsDefault),
          reverseCurve: Interval(0.65, 1.0, curve: Md3eMotion.effectsFast),
        );
        final primarySpatial = CurvedAnimation(
          parent: animation,
          curve: Interval(0.32, 1.0, curve: Md3eMotion.spatialFast),
          reverseCurve: Interval(0.65, 1.0, curve: Md3eMotion.effectsFast),
        );
        final secondaryFade = CurvedAnimation(
          parent: secondaryAnimation,
          curve: Interval(0.0, 0.35, curve: Md3eMotion.effectsFast),
          reverseCurve: Interval(0.0, 0.65, curve: Md3eMotion.effectsDefault),
        );
        return FadeTransition(
          opacity: Tween<double>(begin: 1.0, end: 0.0).animate(secondaryFade),
          child: FadeTransition(
            opacity: primaryFade,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.025),
                end: Offset.zero,
              ).animate(primarySpatial),
              child: child,
            ),
          ),
        );
      },
    );
  }

  // The mobile player slides over the intact shell; desktop uses a clean
  // fade-scale transition so switching to/from full-window immersive mode
  // never clips awkwardly across the sidebar or top bar.
  static Page<dynamic> buildPageWithSlideUpTransition({
    required GoRouterState state,
    required Widget child,
  }) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: child,
      transitionDuration: Duration(milliseconds: desktopPlayer ? 220 : 320),
      reverseTransitionDuration: Duration(
        milliseconds: desktopPlayer ? 180 : 260,
      ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (MediaQuery.disableAnimationsOf(context)) return child;
        if (desktopPlayer) {
          final fade = CurvedAnimation(
            parent: animation,
            curve: Md3eMotion.effectsDefault,
            reverseCurve: Md3eMotion.effectsFast,
          );
          final scale = CurvedAnimation(
            parent: animation,
            curve: Md3eMotion.spatialFast,
            reverseCurve: Md3eMotion.effectsFast,
          );
          return FadeTransition(
            opacity: fade,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.965, end: 1.0).animate(scale),
              child: child,
            ),
          );
        }
        return SlideTransition(
          position: animation
              .drive(CurveTween(curve: Curves.easeOutCubic))
              .drive(Tween(begin: const Offset(0, 1), end: Offset.zero)),
          child: child,
        );
      },
    );
  }
}
