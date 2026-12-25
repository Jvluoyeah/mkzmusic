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
        final expandSpring = Interval(
          0.16,
          1.0,
          curve: motion.spring(MotionScene.cardExpand),
        );
        const primaryFadeIn = Interval(0.22, 0.72, curve: MotionCurves.effects);
        const primaryReverse =
            Interval(0.55, 1.0, curve: MotionCurves.effectsFast);
        const secondaryFadeOut =
            Interval(0.0, 0.34, curve: MotionCurves.effectsFast);
        const secondaryFadeReverse =
            Interval(0.0, 0.55, curve: MotionCurves.effects);
        return AnimatedBuilder(
          animation: Listenable.merge([animation, secondaryAnimation]),
          child: child,
          builder: (_, c) {
            final pT = animation.value.clamp(0.0, 1.0);
            final pRev = animation.status == AnimationStatus.reverse;
            final pFade = (pRev ? primaryReverse : primaryFadeIn)
                .transform(pT)
                .clamp(0.0, 1.0);
            final pSpatial = (pRev ? primaryReverse : expandSpring).transform(pT);
            final sT = secondaryAnimation.value.clamp(0.0, 1.0);
            final sRev = secondaryAnimation.status == AnimationStatus.reverse;
            final sFade = 1.0 -
                (sRev ? secondaryFadeReverse : secondaryFadeOut)
                    .transform(sT)
                    .clamp(0.0, 1.0);
            final sScale = 1.0 +
                ((motion.isFluid ? 0.972 : 0.986) - 1.0) *
                    MotionCurves.effects.transform(sT);
            final pScale = (motion.isFluid ? 0.968 : 0.985) +
                (1.0 - (motion.isFluid ? 0.968 : 0.985)) * pSpatial;
            final pDy = (motion.isFluid ? 0.055 : 0.032) * (1.0 - pSpatial);
            return Opacity(
              opacity: (pFade * sFade).clamp(0.0, 1.0),
              child: Transform.scale(
                scale: (sScale * pScale).clamp(0.85, 1.05),
                child: FractionalTranslation(
                  translation: Offset(0, pDy),
                  child: c,
                ),
              ),
            );
          },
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
          const fadeIn = Interval(0.0, 0.32, curve: MotionCurves.effects);
          const fadeOut = Interval(0.55, 1.0, curve: MotionCurves.effectsFast);
          return AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (_, c) {
              final t = animation.value.clamp(0.0, 1.0);
              final rev = animation.status == AnimationStatus.reverse;
              final fade = (rev ? fadeOut : fadeIn).transform(t).clamp(0.0, 1.0);
              final spatial = (rev ? MotionCurves.effects : expandSpring)
                  .transform(t);
              final dy = (motion.isFluid ? 0.085 : 0.055) * (1.0 - spatial);
              final minScale = motion.isFluid ? 0.92 : 0.948;
              final scale = minScale + (1.0 - minScale) * spatial;
              return Opacity(
                opacity: fade,
                child: FractionalTranslation(
                  translation: Offset(0, dy),
                  child: Transform.scale(
                    scale: scale.clamp(0.85, 1.05),
                    child: c,
                  ),
                ),
              );
            },
          );
        }
        const mobileFadeIn = Interval(0.0, 0.30, curve: MotionCurves.effects);
        const mobileFadeOut =
            Interval(0.60, 1.0, curve: MotionCurves.effectsFast);
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (_, c) {
            final t = animation.value.clamp(0.0, 1.0);
            final rev = animation.status == AnimationStatus.reverse;
            final fade = (rev ? mobileFadeOut : mobileFadeIn)
                .transform(t)
                .clamp(0.0, 1.0);
            final slide = (rev ? MotionCurves.effects : expandSpring)
                .transform(t);
            return Opacity(
              opacity: fade,
              child: FractionalTranslation(
                translation: Offset(0, 1.0 - slide),
                child: c,
              ),
            );
          },
        );
      },
    );
  }
}
