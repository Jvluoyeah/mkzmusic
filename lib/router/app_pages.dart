import '../common/player_keys.dart' show desktopPlayer;
import 'package:mikazsukis_playlist/pages/home/home_page.dart';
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
        child: SearchPage(
          initialQuery: state.extra is String ? state.extra as String : null,
        ),
      ),
    ),
    if (desktopPlayer) _player,
    GoRoute(
      path: AppRouter.playlist,
      pageBuilder: (context, state) => _buildFadeScaleTransition(
        state: state,
        child: state.extra is int
            ? PlaylistPage(state.extra as int)
            : const HomePage(),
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
    GoRoute(
      path: AppRouter.mv,
      builder: (c, s) =>
          s.extra is int ? MvPage(s.extra as int) : const HomePage(),
    ),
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

  static bool _mobilePlayerDragDismissed = false;

  /// Marks that the mobile player route is being dismissed by an interactive
  /// drag gesture that has already slid the page off-screen, so the route
  /// transition skips a redundant second reverse slide.
  static void markMobilePlayerDragDismissed() {
    _mobilePlayerDragDismissed = true;
  }

  static bool _consumeMobilePlayerDragDismissed() {
    if (!_mobilePlayerDragDismissed) return false;
    _mobilePlayerDragDismissed = false;
    return true;
  }

  // The mobile player rises as a non-opaque sheet with spring physics so
  // interactive vertical drag-to-dismiss reveals the live underlying page;
  // desktop rises smoothly with spring scale + vertical lift.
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
              ? const Duration(milliseconds: 500)
              : MotionPresets.playerMobileTransition);
    final baseReverse = Duration(
      milliseconds: (baseForward.inMilliseconds * 0.78).round(),
    );
    return CustomTransitionPage(
      key: state.pageKey,
      opaque: desktopPlayer,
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
        return _MobilePlayRouteTransition(
          animation: animation,
          expandSpring: expandSpring,
          child: child,
        );
      },
    );
  }
}

class _MobilePlayRouteTransition extends StatefulWidget {
  final Animation<double> animation;
  final Curve expandSpring;
  final Widget child;

  const _MobilePlayRouteTransition({
    required this.animation,
    required this.expandSpring,
    required this.child,
  });

  @override
  State<_MobilePlayRouteTransition> createState() =>
      _MobilePlayRouteTransitionState();
}

class _MobilePlayRouteTransitionState
    extends State<_MobilePlayRouteTransition> {
  bool _dragDismissed = false;

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_onStatus);
  }

  @override
  void didUpdateWidget(covariant _MobilePlayRouteTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      oldWidget.animation.removeStatusListener(_onStatus);
      widget.animation.addStatusListener(_onStatus);
    }
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onStatus);
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse) {
      if (AppPages._consumeMobilePlayerDragDismissed() && !_dragDismissed) {
        setState(() => _dragDismissed = true);
      }
    } else if (status == AnimationStatus.forward && _dragDismissed) {
      setState(() => _dragDismissed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_dragDismissed) {
      return const IgnorePointer(child: SizedBox.shrink());
    }
    return AnimatedBuilder(
      animation: widget.animation,
      child: widget.child,
      builder: (_, c) {
        final t = widget.animation.value.clamp(0.0, 1.0);
        final rev = widget.animation.status == AnimationStatus.reverse;
        final slide = (rev
                ? MotionCurves.effects.transform(t)
                : widget.expandSpring.transform(t))
            .clamp(0.0, 1.04);
        final dy = (1.0 - slide).clamp(-0.02, 1.0);
        final cornerRadius = ((1.0 - t) * 28.0).clamp(0.0, 28.0);
        final scrimAlpha = (t * 0.44).clamp(0.0, 0.44);
        final settled = t >= 0.999 && !rev;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(
                  color: Colors.black.withValues(
                    alpha: settled ? 0.0 : scrimAlpha,
                  ),
                ),
              ),
            ),
            FractionalTranslation(
              translation: Offset(0, dy),
              child: ClipRRect(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(cornerRadius),
                ),
                clipBehavior: cornerRadius > 0.5 ? Clip.antiAlias : Clip.none,
                child: c,
              ),
            ),
          ],
        );
      },
    );
  }
}
