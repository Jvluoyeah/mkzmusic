import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_physics/flutter_physics.dart';

import 'motion_controller.dart';
import 'motion_curves.dart';
import 'motion_presets.dart';
import 'motion_style.dart';
import 'motion_theme.dart';

/// Tactile press-scale feedback backed by [MotionController] spring physics.
///
/// Rapidly pressing and releasing mid-flight preserves momentum smoothly
/// without snapping or accumulating animation tasks.
class MotionPressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final MotionScene scene;
  final bool enabled;

  const MotionPressScale({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.93,
    this.scene = MotionScene.buttonFeedback,
    this.enabled = true,
  });

  @override
  State<MotionPressScale> createState() => _MotionPressScaleState();
}

class _MotionPressScaleState extends State<MotionPressScale>
    with SingleTickerProviderStateMixin {
  late final MotionController _ctrl = MotionController.unbounded(
    vsync: this,
    value: 1.0,
    initialScene: widget.scene,
    debugLabel: 'MotionPressScale',
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MotionPressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled &&
        !widget.enabled &&
        (_ctrl.isAnimating || (_ctrl.value - 1.0).abs() > 0.001)) {
      final theme = MotionTheme.maybeOf(context);
      _ctrl.animateTo(1.0, scene: widget.scene, theme: theme);
    }
  }

  void _pressDown() {
    if (!widget.enabled) return;
    final theme = MotionTheme.maybeOf(context);
    final target = theme.isReduced
        ? 0.97
        : (theme.isFluid ? widget.pressedScale - 0.015 : widget.pressedScale);
    _ctrl.animateTo(target, scene: widget.scene, theme: theme);
  }

  void _release() {
    if (!widget.enabled &&
        !_ctrl.isAnimating &&
        (_ctrl.value - 1.0).abs() <= 0.001) {
      return;
    }
    final theme = MotionTheme.maybeOf(context);
    _ctrl.animateTo(1.0, scene: widget.scene, theme: theme);
  }

  @override
  Widget build(BuildContext context) {
    // Always keep Transform.scale mounted with a stable Element tree so
    // starting a press animation NEVER unmounts/remounts an inner InkWell's
    // TapGestureRecognizer mid-click.
    Widget scaled = AnimatedBuilder(
      animation: _ctrl.animation,
      child: widget.child,
      builder: (context, child) {
        final scale = _ctrl.value.clamp(0.80, 1.15);
        return Transform.scale(scale: scale, child: child);
      },
    );
    if (widget.onTap != null) {
      scaled = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: widget.onTap,
        child: scaled,
      );
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _pressDown(),
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: scaled,
    );
  }
}

/// Expressive favorite / heart pop animation driven by [MotionScene.favorite].
///
/// Animates only when [isLiked] transitions to true (zero idle tickers).
class MotionFavoriteScale extends StatefulWidget {
  final bool isLiked;
  final Widget child;

  const MotionFavoriteScale({
    super.key,
    required this.isLiked,
    required this.child,
  });

  @override
  State<MotionFavoriteScale> createState() => _MotionFavoriteScaleState();
}

class _MotionFavoriteScaleState extends State<MotionFavoriteScale>
    with SingleTickerProviderStateMixin {
  late final MotionController _ctrl = MotionController.unbounded(
    vsync: this,
    value: 1.0,
    initialScene: MotionScene.favorite,
    debugLabel: 'MotionFavoriteScale',
  );

  @override
  void didUpdateWidget(covariant MotionFavoriteScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isLiked && widget.isLiked) {
      final theme = MotionTheme.maybeOf(context);
      if (theme.isReduced) return;
      // Inject an upward pop velocity impulse so the heart blooms and settles
      // back to 1.0 organically with a single spring simulation.
      _ctrl.jumpTo(0.84);
      _ctrl.animateTo(
        1.0,
        scene: MotionScene.favorite,
        theme: theme,
        velocityOverride: theme.isFluid ? 6.5 : 4.5,
      );
    } else if (oldWidget.isLiked && !widget.isLiked) {
      final theme = MotionTheme.maybeOf(context);
      if (theme.isReduced) return;
      _ctrl.jumpTo(0.92);
      _ctrl.animateTo(1.0, scene: MotionScene.buttonFeedback, theme: theme);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl.animation,
      child: widget.child,
      builder: (context, child) {
        final s = _ctrl.value.clamp(0.75, 1.38);
        return Transform.scale(scale: s, child: child);
      },
    );
  }
}

/// Physics-driven implicit scale widget backed by `AScale`.
class MotionScale extends StatelessWidget {
  final double scale;
  final Widget child;
  final MotionScene scene;
  final Alignment alignment;

  const MotionScale({
    super.key,
    required this.scale,
    required this.child,
    this.scene = MotionScene.buttonFeedback,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    final motion = MotionTheme.of(context);
    if (motion.isReduced) {
      return AnimatedScale(
        scale: scale,
        alignment: alignment,
        duration: motion.effectsFast,
        curve: MotionCurves.effects,
        child: child,
      );
    }
    return AScale(
      scale: scale,
      alignment: alignment,
      physics: motion.spring(scene),
      child: child,
    );
  }
}

/// Physics-driven implicit container widget backed by `AContainer` for
/// velocity-preserving shape morphing and sizing.
class MotionContainer extends StatelessWidget {
  final Widget? child;
  final double? width;
  final double? height;
  final EdgeInsets? padding;
  final EdgeInsets? margin;
  final Alignment? alignment;
  final BoxDecoration? decoration;
  final BoxConstraints? constraints;
  final Clip clipBehavior;
  final MotionScene scene;

  const MotionContainer({
    super.key,
    this.child,
    this.width,
    this.height,
    this.padding,
    this.margin,
    this.alignment,
    this.decoration,
    this.constraints,
    this.clipBehavior = Clip.none,
    this.scene = MotionScene.cardExpand,
  });

  @override
  Widget build(BuildContext context) {
    final motion = MotionTheme.of(context);
    if (motion.isReduced) {
      return AnimatedContainer(
        duration: motion.effectsFast,
        curve: MotionCurves.effects,
        width: width,
        height: height,
        padding: padding,
        margin: margin,
        alignment: alignment,
        decoration: decoration,
        constraints: constraints,
        clipBehavior: clipBehavior,
        child: child,
      );
    }
    return AContainer(
      physics: motion.spring(scene),
      width: width,
      height: height,
      padding: padding,
      margin: margin,
      alignment: alignment,
      decoration: decoration,
      constraints: constraints,
      clipBehavior: clipBehavior,
      child: child,
    );
  }
}

/// Lightweight native-curve staggered entrance for home sections and headers.
/// Never spawns physics controllers per list item.
class MotionSlideFadeEntrance extends StatelessWidget {
  final int delayMs;
  final double offsetY;
  final Widget child;

  const MotionSlideFadeEntrance({
    super.key,
    this.delayMs = 0,
    this.offsetY = 14,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final motion = MotionTheme.of(context);
    if (motion.isReduced) return child;
    final total = motion.duration(
      Duration(milliseconds: MotionPresets.listEntrance.inMilliseconds + delayMs),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: total,
      curve: MotionCurves.listEntrance,
      builder: (context, t, child) {
        final clamped = t.clamp(0.0, 1.0);
        return Opacity(
          opacity: clamped,
          child: Transform.translate(
            offset: Offset(0, (1.0 - clamped) * offsetY),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Interactive vertical drag-to-dismiss host for the mobile player page.
///
/// Features:
/// - Moves the entire player surface (backdrop + foreground) 1:1 with the
///   finger, revealing the live underlying route through a fading dim scrim.
/// - Exact release velocity continuation with crisp off-screen exit (no tail
///   stall and no bounce-back flash while the route pops).
/// - Optional [canStartDrag] predicate so nested scrollables (such as full-page
///   lyrics) never conflict with dismiss gestures.
class MotionDragDismissContainer extends StatefulWidget {
  final Widget child;
  final VoidCallback onDismiss;
  final bool enabled;
  final bool Function(Offset globalPosition)? canStartDrag;
  final Color scrimColor;
  final double maxScrimOpacity;

  const MotionDragDismissContainer({
    super.key,
    required this.child,
    required this.onDismiss,
    this.enabled = true,
    this.canStartDrag,
    this.scrimColor = Colors.black,
    this.maxScrimOpacity = 0.44,
  });

  @override
  State<MotionDragDismissContainer> createState() =>
      _MotionDragDismissContainerState();
}

class _MotionDragDismissContainerState extends State<MotionDragDismissContainer>
    with SingleTickerProviderStateMixin {
  late final MotionController _progress = MotionController.unbounded(
    vsync: this,
    value: 0.0,
    initialScene: MotionScene.gestureRelease,
    debugLabel: 'MotionDragDismiss',
  );
  bool _dragging = false;
  bool _dismissing = false;
  bool _dismissed = false;
  bool _crossedThreshold = false;

  static const double _dismissThreshold = 0.22;

  @override
  void didUpdateWidget(covariant MotionDragDismissContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled) {
      _dragging = false;
      _dismissing = false;
      _dismissed = false;
      _crossedThreshold = false;
      _progress.jumpTo(0.0);
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  void _finishDismiss() {
    if (!mounted || _dismissed) return;
    _dismissed = true;
    widget.onDismiss();
    // Keep the sheet off-screen while the route pops. Only spring back if
    // onDismiss did not pop the route (e.g. blocked or standalone test harness).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      final stillTop = route == null || route.isCurrent;
      if (stillTop) {
        _dismissing = false;
        _dismissed = false;
        _crossedThreshold = false;
        _progress.animateTo(
          0.0,
          scene: MotionScene.gestureRelease,
          theme: MotionTheme.maybeOf(context),
        );
      }
    });
  }

  void _onDragStart(DragStartDetails details) {
    if (!widget.enabled || _dismissing || _dismissed) return;
    final allow = widget.canStartDrag?.call(details.globalPosition) ?? true;
    if (!allow) return;
    _dragging = true;
    _crossedThreshold = _progress.value > _dismissThreshold;
    _progress.stop();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!widget.enabled || !_dragging || _dismissing || _dismissed) return;
    final height = MediaQuery.sizeOf(context).height;
    if (height <= 0) return;
    final delta = details.primaryDelta ?? 0.0;
    final next = _progress.value + delta / height;
    // Allow subtle rubber-band resistance if pulled upward past 0.
    _progress.value = next < 0
        ? (next * 0.18).clamp(-0.04, 0.0)
        : next.clamp(0.0, 1.0);
    final over = _progress.value > _dismissThreshold;
    if (over != _crossedThreshold) {
      _crossedThreshold = over;
      HapticFeedback.selectionClick();
    }
  }

  void _onDragEnd(DragEndDetails details) {
    if (!widget.enabled || !_dragging || _dismissing || _dismissed) return;
    _dragging = false;
    final motion = MotionTheme.maybeOf(context);
    final height = MediaQuery.sizeOf(context).height;
    final pxVelocity = details.primaryVelocity ?? 0.0;
    final normalizedVelocity = height > 0 ? pxVelocity / height : 0.0;
    final shouldDismiss =
        _progress.value > _dismissThreshold ||
        (pxVelocity > 560 && _progress.value > 0.03);

    if (shouldDismiss) {
      _dismissing = true;
      if (motion.isReduced || !motion.gesturePhysicsEnabled) {
        _progress.jumpTo(1.0);
        _finishDismiss();
        return;
      }
      final remaining = (1.0 - _progress.value).clamp(0.0, 1.0);
      final exitSpeed = math.max(normalizedVelocity, 2.4);
      final ms = ((remaining / exitSpeed) * 1000).round().clamp(110, 210);
      _progress
          .animateWithCurve(
            1.0,
            duration: motion.duration(Duration(milliseconds: ms)),
            curve: Curves.easeOutCubic,
          )
          .whenCompleteOrCancel(_finishDismiss);
      return;
    }

    _crossedThreshold = false;
    if (!motion.gesturePhysicsEnabled || motion.isReduced) {
      _progress.animateWithCurve(
        0.0,
        duration: motion.effectsFast,
        curve: MotionCurves.effects,
      );
      return;
    }
    _progress.animateTo(
      0.0,
      scene: MotionScene.gestureRelease,
      theme: motion,
      velocityOverride: normalizedVelocity.clamp(-8.0, 8.0),
    );
  }

  void _onDragCancel() {
    if (!_dragging || _dismissing || _dismissed) return;
    _dragging = false;
    _crossedThreshold = false;
    final motion = MotionTheme.maybeOf(context);
    _progress.animateTo(
      0.0,
      scene: MotionScene.gestureRelease,
      theme: motion,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: _onDragStart,
      onVerticalDragUpdate: _onDragUpdate,
      onVerticalDragEnd: _onDragEnd,
      onVerticalDragCancel: _onDragCancel,
      child: AnimatedBuilder(
        animation: _progress.animation,
        child: widget.child,
        builder: (context, child) {
          final p = _progress.value;
          final height = MediaQuery.sizeOf(context).height;
          final clamped = p.clamp(0.0, 1.0);
          final dy = p * height;
          final scale = (1.0 - clamped * 0.06).clamp(0.90, 1.01);
          final radius = (clamped * 30.0).clamp(0.0, 30.0);
          final scrimOpacity = clamped > 0.001
              ? ((1.0 - clamped) * widget.maxScrimOpacity).clamp(0.0, 1.0)
              : 0.0;
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: widget.scrimColor.withValues(alpha: scrimOpacity),
                  ),
                ),
              ),
              Transform.translate(
                offset: Offset(0, dy),
                child: Transform.scale(
                  scale: scale,
                  alignment: Alignment.topCenter,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    clipBehavior: radius > 0.5 ? Clip.antiAlias : Clip.none,
                    child: child,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
