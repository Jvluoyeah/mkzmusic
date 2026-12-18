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
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mikazsukis_playlist/common/player_keys.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';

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
    GoRoute(
      path: AppRouter.play,
      pageBuilder: (context, state) {
        final appleDesktop =
            desktopPlayer &&
            ProviderScope.containerOf(
              context,
              listen: false,
            ).read(appearanceProvider).appleNowPlaying;
        if (appleDesktop) {
          return NoTransitionPage<void>(
            key: state.pageKey,
            child: const DesktopPlayPage(),
          );
        }
        return buildPageWithSlideUpTransition(
          state: state,
          child: const DesktopPlayPage(),
        );
      },
    ),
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

  static final rootRouter = [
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
          curve: const Interval(0.35, 1.0, curve: Curves.easeOutCubic),
          reverseCurve: const Interval(0.65, 1.0, curve: Curves.easeInCubic),
        );
        final secondaryFade = CurvedAnimation(
          parent: secondaryAnimation,
          curve: const Interval(0.0, 0.35, curve: Curves.easeOutCubic),
          reverseCurve: const Interval(0.0, 0.65, curve: Curves.easeOutCubic),
        );
        return FadeTransition(
          opacity: Tween<double>(begin: 1.0, end: 0.0).animate(secondaryFade),
          child: FadeTransition(
            opacity: primaryFade,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.02),
                end: Offset.zero,
              ).animate(primaryFade),
              child: child,
            ),
          ),
        );
      },
    );
  }

  /// Non-overlapping slide-up transition for the full-screen Now Playing view.
  static Page<dynamic> buildPageWithSlideUpTransition({
    required GoRouterState state,
    required Widget child,
  }) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: child,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final primaryFade = CurvedAnimation(
          parent: animation,
          curve: const Interval(0.35, 1.0, curve: Curves.easeOutCubic),
          reverseCurve: const Interval(0.65, 1.0, curve: Curves.easeInCubic),
        );
        final secondaryFade = CurvedAnimation(
          parent: secondaryAnimation,
          curve: const Interval(0.0, 0.35, curve: Curves.easeOutCubic),
          reverseCurve: const Interval(0.0, 0.65, curve: Curves.easeOutCubic),
        );
        return FadeTransition(
          opacity: Tween<double>(begin: 1.0, end: 0.0).animate(secondaryFade),
          child: FadeTransition(
            opacity: primaryFade,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.0, 0.06),
                end: Offset.zero,
              ).animate(primaryFade),
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surface,
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}
