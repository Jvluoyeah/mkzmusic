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

/// Content builder for [MotionSnapSheet] & [showMotionSnapSheet].
/// Attach [scrollController] to the primary scrollable inside the sheet (if any)
/// to get seamless scroll-to-drag handoff and detent expansion.
typedef MotionSnapSheetBuilder =
    Widget Function(BuildContext context, ScrollController scrollController);

/// Presents a physics-driven modal bottom sheet backed by [MotionSnapSheet] and
/// [MotionController].
///
/// Features:
/// - Spring entrance & velocity-preserving release (`Natural` / `Fluid` aware).
/// - Optional multi-stop [detents] (e.g. `[0.65, 0.90]`) with velocity
///   projection and seamless inner `ScrollController` handoff.
/// - Logarithmic top over-drag rubber-banding with seamless bottom fill.
/// - Bounded scrim opacity driven by native [MotionCurves.effects].
/// - Automatic downgrade to concise native curves when Reduce Motion is active.
Future<T?> showMotionSnapSheet<T>({
  required BuildContext context,
  required MotionSnapSheetBuilder builder,
  Widget Function(BuildContext context, Widget child)? chromeBuilder,
  List<double>? detents,
  double? initialExtent,
  double maxHeightFraction = 0.92,
  double maxWidth = 640.0,
  Color barrierColor = const Color(0x5C000000),
  bool barrierDismissible = true,
  bool enableDrag = true,
  bool useRootNavigator = false,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final capturedThemes = InheritedTheme.capture(
    from: context,
    to: navigator.context,
  );
  return navigator.push<T>(
    PageRouteBuilder<T>(
      opaque: false,
      barrierDismissible: false,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (routeCtx, _, _) => capturedThemes.wrap(
        MotionSnapSheet(
          detents: detents,
          initialExtent: initialExtent,
          maxHeightFraction: maxHeightFraction,
          maxWidth: maxWidth,
          barrierColor: barrierColor,
          barrierDismissible: barrierDismissible,
          enableDrag: enableDrag,
          chromeBuilder: chromeBuilder,
          builder: builder,
          onDismissed: () {
            final nav = Navigator.of(routeCtx);
            if (nav.canPop()) nav.pop();
          },
        ),
      ),
    ),
  );
}

/// Physics-driven snapping bottom sheet host.
///
/// Can be driven via [showMotionSnapSheet] or hosted directly in widget trees
/// and tests.
class MotionSnapSheet extends StatefulWidget {
  final MotionSnapSheetBuilder builder;
  final Widget Function(BuildContext context, Widget child)? chromeBuilder;
  final List<double>? detents;
  final double? initialExtent;
  final double maxHeightFraction;
  final double maxWidth;
  final Color barrierColor;
  final bool barrierDismissible;
  final bool enableDrag;
  final VoidCallback onDismissed;

  const MotionSnapSheet({
    super.key,
    required this.builder,
    required this.onDismissed,
    this.chromeBuilder,
    this.detents,
    this.initialExtent,
    this.maxHeightFraction = 0.92,
    this.maxWidth = 640.0,
    this.barrierColor = const Color(0x5C000000),
    this.barrierDismissible = true,
    this.enableDrag = true,
  });

  @override
  State<MotionSnapSheet> createState() => _MotionSnapSheetState();
}

class _MotionSnapSheetState extends State<MotionSnapSheet>
    with SingleTickerProviderStateMixin {
  late final MotionController _extent = MotionController.unbounded(
    vsync: this,
    value: 0.0,
    initialScene: MotionScene.dialog,
    debugLabel: 'MotionSnapSheet',
  );
  late final _SnapSheetScrollController _scrollController =
      _SnapSheetScrollController(this);
  final GlobalKey _sheetSurfaceKey = GlobalKey();

  late List<double> _detents;
  bool _hasDetents = false;
  bool _dragging = false;
  bool _scrollDragging = false;
  bool _closing = false;
  bool _dismissed = false;
  bool _allowDirectPop = false;
  bool _crossedDismiss = false;
  int _lastDetentIndex = 0;
  double _rawOverDrag = 0.0;
  double _baseAutoHeight = 0.0;
  double _cachedViewportH = 800.0;

  double get _minDetent => _hasDetents ? _detents.first : 1.0;
  double get _maxDetent => _hasDetents ? _detents.last : 1.0;

  bool get isScrollDragging => _scrollDragging;
  bool get canExpandMore =>
      widget.enableDrag &&
      _hasDetents &&
      !_closing &&
      _extent.value < _maxDetent - 0.002;

  @override
  void initState() {
    super.initState();
    _syncDetents();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _closing || _dismissed) return;
      _captureAutoHeight();
      _animateOpen();
    });
  }

  @override
  void didUpdateWidget(covariant MotionSnapSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.detents != widget.detents ||
        oldWidget.initialExtent != widget.initialExtent) {
      _syncDetents();
    }
  }

  void _syncDetents() {
    final raw = widget.detents;
    if (raw != null && raw.isNotEmpty) {
      _detents = raw.map((d) => d.clamp(0.25, 0.94)).toSet().toList()..sort();
      _hasDetents = true;
    } else {
      _detents = const [1.0];
      _hasDetents = false;
    }
    final target = _initialTargetExtent();
    _lastDetentIndex = _nearestDetentIndex(target);
  }

  double _initialTargetExtent() {
    if (!_hasDetents) return 1.0;
    if (widget.initialExtent != null) {
      final idx = _nearestDetentIndex(widget.initialExtent!);
      return _detents[idx];
    }
    return _detents.first;
  }

  int _nearestDetentIndex(double value) {
    var bestIdx = 0;
    var bestDist = (value - _detents.first).abs();
    for (var i = 1; i < _detents.length; i++) {
      final d = (value - _detents[i]).abs();
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  double _rubberBand(double excess, {double limit = 0.055}) {
    if (excess <= 0) return 0.0;
    return limit * (1.0 - math.exp(-(excess * 0.42) / limit));
  }

  double _measureScaleHeight({bool allowLayoutQuery = true}) {
    if (_hasDetents) return _cachedViewportH.clamp(240.0, 2400.0);
    if (_baseAutoHeight > 40) return _baseAutoHeight;
    if (allowLayoutQuery) {
      final ro = _sheetSurfaceKey.currentContext?.findRenderObject();
      if (ro is RenderBox && ro.hasSize && ro.size.height > 40) {
        return ro.size.height;
      }
    }
    return (_cachedViewportH * 0.5).clamp(200.0, 720.0);
  }

  void _captureAutoHeight() {
    if (_hasDetents) return;
    final ro = _sheetSurfaceKey.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.hasSize && ro.size.height > 40) {
      _baseAutoHeight = ro.size.height;
    }
  }

  void _animateOpen() {
    final motion = MotionTheme.maybeOf(context);
    final target = _initialTargetExtent();
    if (motion.isReduced) {
      _extent.animateWithCurve(
        target,
        duration: motion.effectsFast,
        curve: MotionCurves.effects,
      );
      return;
    }
    _extent.animateTo(target, scene: MotionScene.dialog, theme: motion);
  }

  void _dismissWithAnimation({double downwardVelocityPx = 0.0}) {
    if (_closing || _dismissed) return;
    _closing = true;
    _dragging = false;
    _scrollDragging = false;
    _rawOverDrag = 0.0;
    final motion = MotionTheme.maybeOf(context);

    void finish() {
      if (!mounted || _dismissed) return;
      _dismissed = true;
      _allowDirectPop = true;
      widget.onDismissed();
    }

    if (motion.isReduced || !motion.gesturePhysicsEnabled) {
      _extent
          .animateWithCurve(
            0.0,
            duration: motion.effectsFast,
            curve: MotionCurves.effects,
          )
          .whenCompleteOrCancel(finish);
      return;
    }
    final scaleH = _measureScaleHeight();
    final remaining = _extent.value.clamp(0.0, 1.0);
    final normVel = (downwardVelocityPx / scaleH).clamp(0.0, 12.0);
    final exitSpeed = math.max(normVel, 2.8);
    final ms = ((remaining / exitSpeed) * 1000).round().clamp(115, 210);
    _extent
        .animateWithCurve(
          0.0,
          duration: motion.duration(Duration(milliseconds: ms)),
          curve: Curves.easeOutCubic,
        )
        .whenCompleteOrCancel(finish);
  }

  /// Applies a user vertical drag delta (`dy > 0` downward, `dy < 0` upward).
  /// Returns unconsumed residual delta (only non-zero when expanding from
  /// scroll handoff reaches `_maxDetent`).
  double _applyDragDelta(double dy, {required bool fromScroll}) {
    if (!widget.enableDrag || _closing || _dismissed) return dy;
    final motion = MotionTheme.maybeOf(context);
    final scaleH = _measureScaleHeight();
    if (scaleH <= 0) return 0.0;

    // Positive deltaFraction means expanding upward; negative means pulling down.
    final deltaFraction = -dy / scaleH;

    // If pulled above _maxDetent, track elastic rubber-band excess cleanly.
    if (_rawOverDrag > 0 || (_extent.value >= _maxDetent && deltaFraction > 0)) {
      if (fromScroll && deltaFraction > 0) {
        // Reached max detent while scrolling up — hand remaining upward drag
        // immediately back to the inner ScrollPosition!
        _rawOverDrag = 0.0;
        _extent.value = _maxDetent;
        _scrollDragging = false;
        return dy;
      }
      final nextRaw = _rawOverDrag + deltaFraction;
      if (nextRaw <= 0) {
        _rawOverDrag = 0.0;
        _extent.value = (_maxDetent + nextRaw).clamp(0.0, _maxDetent);
      } else {
        _rawOverDrag = nextRaw;
        final over = motion.isReduced
            ? 0.0
            : _rubberBand(
                _rawOverDrag,
                limit: _hasDetents
                    ? (0.96 - _maxDetent).clamp(0.02, 0.055)
                    : 0.065,
              );
        _extent.value = _maxDetent + over;
      }
      return 0.0;
    }

    final candidate = _extent.value + deltaFraction;
    if (fromScroll && candidate >= _maxDetent && deltaFraction > 0) {
      final usedFraction = (_maxDetent - _extent.value).clamp(0.0, 1.0);
      final residualFraction = deltaFraction - usedFraction;
      _extent.value = _maxDetent;
      _scrollDragging = false;
      _checkDetentHaptics();
      return -(residualFraction * scaleH);
    }

    if (candidate > _maxDetent) {
      _rawOverDrag = candidate - _maxDetent;
      final over = motion.isReduced
          ? 0.0
          : _rubberBand(
              _rawOverDrag,
              limit: _hasDetents
                  ? (0.96 - _maxDetent).clamp(0.02, 0.055)
                  : 0.065,
            );
      _extent.value = _maxDetent + over;
    } else {
      _extent.value = candidate.clamp(0.0, _maxDetent);
    }
    _checkDetentHaptics();
    return 0.0;
  }

  void _checkDetentHaptics() {
    final dismissLine = _minDetent * 0.72;
    final overDismiss = _extent.value < dismissLine;
    if (overDismiss != _crossedDismiss) {
      _crossedDismiss = overDismiss;
      HapticFeedback.selectionClick();
    }
    if (_hasDetents && _detents.length > 1 && !overDismiss) {
      final nearest = _nearestDetentIndex(_extent.value);
      if (nearest != _lastDetentIndex) {
        _lastDetentIndex = nearest;
        HapticFeedback.selectionClick();
      }
    }
  }

  void _finishDrag({required double downwardVelocityPx}) {
    if (_closing || _dismissed) return;
    _dragging = false;
    _scrollDragging = false;
    _rawOverDrag = 0.0;
    _crossedDismiss = false;

    final motion = MotionTheme.maybeOf(context);
    final scaleH = _measureScaleHeight();
    final extent = _extent.value;
    final dismissLine = _minDetent * 0.72;
    final fastFlingDown =
        downwardVelocityPx > 540 && extent < _minDetent + 0.06;

    if (extent < dismissLine || fastFlingDown) {
      _dismissWithAnimation(downwardVelocityPx: downwardVelocityPx);
      return;
    }

    final upwardVelFraction = (-downwardVelocityPx / scaleH).clamp(-6.0, 6.0);
    double target;
    if (_hasDetents && _detents.length > 1) {
      final projected =
          extent + (upwardVelFraction * 0.14).clamp(-0.22, 0.22);
      final idx = _nearestDetentIndex(projected);
      _lastDetentIndex = idx;
      target = _detents[idx];
    } else {
      target = _minDetent;
    }

    if (motion.isReduced || !motion.gesturePhysicsEnabled) {
      _extent.animateWithCurve(
        target,
        duration: motion.effectsFast,
        curve: MotionCurves.effects,
      );
      return;
    }
    _extent.animateTo(
      target,
      scene: MotionScene.gestureRelease,
      theme: motion,
      velocityOverride: upwardVelFraction,
    );
  }

  // Hooks invoked by [_SnapSheetScrollPosition].
  double _consumeScrollDrag(double scrollDelta) {
    if (!widget.enableDrag || _closing || _dismissed) return scrollDelta;
    if (!_scrollDragging) {
      _scrollDragging = true;
      _captureAutoHeight();
      _extent.stop();
      _rawOverDrag = 0.0;
      _crossedDismiss = _extent.value < _minDetent * 0.72;
    }
    return _applyDragDelta(scrollDelta, fromScroll: true);
  }

  void _endScrollDrag({required double downwardVelocityPx}) {
    if (!_scrollDragging) return;
    _finishDrag(downwardVelocityPx: downwardVelocityPx);
  }

  void _onOuterDragStart(DragStartDetails details) {
    if (!widget.enableDrag || _closing || _dismissed) return;
    _dragging = true;
    _captureAutoHeight();
    _rawOverDrag = 0.0;
    _crossedDismiss = _extent.value < _minDetent * 0.72;
    _extent.stop();
  }

  void _onOuterDragUpdate(DragUpdateDetails details) {
    if (!_dragging || _closing || _dismissed) return;
    _applyDragDelta(details.primaryDelta ?? 0.0, fromScroll: false);
  }

  void _onOuterDragEnd(DragEndDetails details) {
    if (!_dragging || _closing || _dismissed) return;
    _finishDrag(downwardVelocityPx: details.primaryVelocity ?? 0.0);
  }

  void _onOuterDragCancel() {
    if (!_dragging || _closing || _dismissed) return;
    _finishDrag(downwardVelocityPx: 0.0);
  }

  @override
  void dispose() {
    _scrollController.detachOwner();
    _scrollController.dispose();
    _extent.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final viewportH = media.size.height;
    final topInset = media.viewPadding.top + 12.0;
    final maxAllowedH = (viewportH - topInset).clamp(160.0, viewportH);
    _cachedViewportH = viewportH;

    final innerContent = widget.builder(context, _scrollController);
    final decoratedContent = widget.chromeBuilder != null
        ? widget.chromeBuilder!(context, innerContent)
        : innerContent;

    final maxBarrierAlpha = widget.barrierColor.a;

    return PopScope(
      canPop: _allowDirectPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _dismissWithAnimation();
        }
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: AnimatedBuilder(
          animation: _extent.animation,
          child: decoratedContent,
          builder: (context, child) {
            final v = _extent.value;
            final openNorm = (v / _minDetent).clamp(0.0, 1.0);
            final scrimCurve = MotionCurves.effects
                .transform(openNorm)
                .clamp(0.0, 1.0);
            final barrierAlpha = (scrimCurve * maxBarrierAlpha).clamp(0.0, 1.0);

            Widget sheet;
            if (_hasDetents) {
              final minPx = (_minDetent * viewportH).clamp(140.0, maxAllowedH);
              final isBelowMin = v <= _minDetent;
              final layoutHeight = isBelowMin
                  ? minPx
                  : (v * viewportH).clamp(minPx, maxAllowedH);
              final dy = isBelowMin
                  ? ((_minDetent - v) * viewportH).clamp(0.0, viewportH)
                  : 0.0;
              sheet = Transform.translate(
                offset: Offset(0, dy),
                child: SizedBox(
                  key: _sheetSurfaceKey,
                  height: layoutHeight,
                  width: double.infinity,
                  child: child,
                ),
              );
            } else {
              final clampedSlide = (1.0 - v).clamp(0.0, 1.2);
              final maxH = (viewportH * widget.maxHeightFraction).clamp(
                160.0,
                maxAllowedH,
              );
              final overPx = v > 1.0
                  ? ((v - 1.0) * _measureScaleHeight(allowLayoutQuery: false))
                        .clamp(0.0, 36.0)
                  : 0.0;
              final minH = (overPx > 0.1 && _baseAutoHeight > 40)
                  ? (_baseAutoHeight + overPx).clamp(0.0, maxH)
                  : 0.0;
              sheet = FractionalTranslation(
                translation: Offset(0, clampedSlide),
                child: ConstrainedBox(
                  key: _sheetSurfaceKey,
                  constraints: BoxConstraints(
                    minHeight: minH,
                    maxHeight: maxH,
                  ),
                  child: child,
                ),
              );
            }

            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.barrierDismissible
                        ? () => _dismissWithAnimation()
                        : null,
                    child: ColoredBox(
                      color: widget.barrierColor.withValues(
                        alpha: barrierAlpha,
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: widget.maxWidth),
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onVerticalDragStart: widget.enableDrag
                          ? _onOuterDragStart
                          : null,
                      onVerticalDragUpdate: widget.enableDrag
                          ? _onOuterDragUpdate
                          : null,
                      onVerticalDragEnd: widget.enableDrag
                          ? _onOuterDragEnd
                          : null,
                      onVerticalDragCancel: widget.enableDrag
                          ? _onOuterDragCancel
                          : null,
                      child: sheet,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SnapSheetScrollController extends ScrollController {
  _MotionSnapSheetState? _owner;

  _SnapSheetScrollController(this._owner);

  void detachOwner() {
    _owner = null;
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return _SnapSheetScrollPosition(
      physics: physics,
      context: context,
      oldPosition: oldPosition,
      getOwner: () => _owner,
    );
  }
}

class _SnapSheetScrollPosition extends ScrollPositionWithSingleContext {
  final _MotionSnapSheetState? Function() getOwner;

  _SnapSheetScrollPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
    required this.getOwner,
  });

  @override
  void applyUserOffset(double delta) {
    final owner = getOwner();
    if (owner == null || !owner.mounted) {
      super.applyUserOffset(delta);
      return;
    }

    // 1. Continue an active scroll-handoff drag on the sheet.
    if (owner.isScrollDragging) {
      final remaining = owner._consumeScrollDrag(delta);
      if (remaining != 0.0) {
        super.applyUserOffset(remaining);
      }
      return;
    }

    // 2. Dragging up while sheet has higher detents expands the sheet first.
    if (delta < 0 && owner.canExpandMore) {
      final remaining = owner._consumeScrollDrag(delta);
      if (remaining != 0.0) {
        super.applyUserOffset(remaining);
      }
      return;
    }

    // 3. Pulling down while list is at top seamlessly hands off to sheet drag.
    if (delta > 0 && pixels <= minScrollExtent + 0.5) {
      owner._consumeScrollDrag(delta);
      return;
    }

    super.applyUserOffset(delta);
  }

  @override
  void goBallistic(double velocity) {
    final owner = getOwner();
    if (owner != null && owner.mounted && owner.isScrollDragging) {
      // Scroll velocity sign is inverted relative to pointer downward velocity.
      owner._endScrollDrag(downwardVelocityPx: -velocity);
      super.goBallistic(0.0);
      return;
    }
    super.goBallistic(velocity);
  }
}
