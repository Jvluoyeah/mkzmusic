import 'package:bujuan_music/pages/home/home_page.dart';
import 'package:bujuan_music/pages/home/today/today_page.dart';
import 'package:bujuan_music/pages/login/login_page.dart';
import 'package:bujuan_music/pages/mv/mv_page.dart';
import 'package:bujuan_music/pages/play/desktop_play_page.dart';
import 'package:bujuan_music/pages/playlist/playlist_page.dart';
import 'package:bujuan_music/pages/search/search_page.dart';
import 'package:bujuan_music/pages/setting/setting_page.dart';
import 'package:bujuan_music/pages/user/user_page.dart';
import 'package:bujuan_music/router/app_router.dart';
import 'package:bujuan_music/splash.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class AppPages {
  static final shellRouter = [
    GoRoute(
      path: AppRouter.home,
      pageBuilder: (context, state) => const NoTransitionPage(child: HomePage()),
    ),
    GoRoute(
      path: AppRouter.search,
      pageBuilder: (context, state) => NoTransitionPage(
        child: SearchPage(initialQuery: state.extra as String?),
      ),
    ),
    GoRoute(
      path: AppRouter.today,
      builder: (context, state) => const TodayPage(),
    ),
    GoRoute(
      path: AppRouter.play,
      pageBuilder: (context, state) => buildPageWithSlideUpTransition(
        state: state,
        child: const DesktopPlayPage(),
      ),
    ),
    GoRoute(
      path: AppRouter.playlist,
      builder: (context, state) => PlaylistPage(state.extra as int),
    ),
    GoRoute(
      path: AppRouter.user,
      pageBuilder: (context, state) => const NoTransitionPage(child: UserPage()),
    ),
    GoRoute(
      path: AppRouter.setting,
      pageBuilder: (context, state) => const NoTransitionPage(child: SettingPage()),
    ),
  ];

  static final rootRouter = [
    GoRoute(path: AppRouter.login, builder: (c, s) => const LoginPage()),
    GoRoute(path: AppRouter.splash, builder: (c, s) => const SplashPage()),
    GoRoute(path: AppRouter.mv, builder: (c, s) => MvPage(s.extra as int)),
  ];

  static Page<dynamic> buildPageWithSlideUpTransition({
    required GoRouterState state,
    required Widget child,
  }) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: child,
      transitionDuration: const Duration(milliseconds: 280),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final tween = Tween(
          begin: const Offset(0.0, 0.12),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic));
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: animation.drive(tween),
            child: child,
          ),
        );
      },
    );
  }
}
