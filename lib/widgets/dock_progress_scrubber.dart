import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../common/theme_settings.dart';
import '../core/motion/motion.dart';
import 'md3e_components.dart';

/// Formats a playback [Duration] into `mm:ss` (or `h:mm:ss` for tracks >= 1h).
String formatDockDuration(Duration value) {
  final clamped = value < Duration.zero ? Duration.zero : value;
  final hours = clamped.inHours;
  final minutes = clamped.inMinutes % 60;
  final seconds = clamped.inSeconds % 60;
  final secText = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$secText';
  }
  return '${minutes.toString().padLeft(2, '0')}:$secText';
}

/// Interactive dock progress bar that supports horizontal drag & press-hold
/// scrubbing with an Apple-style spring-driven floating local-magnification
/// lens right above the finger/pointer so users can precisely choose playback
/// progress without finger occlusion.
class DockProgressScrubber extends StatefulWidget {
  final Duration position;
  final Duration duration;
  final bool isPlaying;
  final Color color;
  final Color trackColor;
  final ValueChanged<Duration> onSeek;

  const DockProgressScrubber({
    super.key,
    required this.position,
    required this.duration,
    required this.isPlaying,
    required this.color,
    required this.trackColor,
    required this.onSeek,
  });

  @override
  State<DockProgressScrubber> createState() => _DockProgressScrubberState();
}

enum _ScrubPrecision {
  standard(1.0, 36.0, null),
  fine(0.4, 18.0, '精细调节'),
  ultraFine(0.18, 10.0, '超精调节');

  const _ScrubPrecision(this.sensitivity, this.windowSeconds, this.badge);
  final double sensitivity;
  final double windowSeconds;
  final String? badge;
}

class _DockProgressScrubberState extends State<DockProgressScrubber>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final GlobalKey _trackKey = GlobalKey();

  /// Spring-driven 0 -> 1 expansion for the magnifier lens & dock track.
  late final MotionController _lensMotion = MotionController.unbounded(
    vsync: this,
    value: 0.0,
    initialScene: MotionScene.liquidGlass,
    debugLabel: 'dock_scrubber_lens',
  );

  /// Bounded opacity controller (strictly uses MotionCurves, never overshoots).
  late final AnimationController _opacityCtrl = AnimationController(
    vsync: this,
    value: 0.0,
    duration: MotionPresets.effectsFast,
  );

  /// Smooth physical horizontal tracking for the floating magnifier lens.
  late final MotionController _lensLeftMotion = MotionController.unbounded(
    vsync: this,
    value: 0.0,
    initialScene: MotionScene.liquidGlass,
    debugLabel: 'dock_scrubber_lens_x',
  );

  /// Smooth optical zoom window (seconds visible inside the magnified ruler).
  late final MotionController _windowSecMotion = MotionController.unbounded(
    vsync: this,
    value: _ScrubPrecision.standard.windowSeconds,
    initialScene: MotionScene.liquidGlass,
    debugLabel: 'dock_scrubber_zoom',
  );

  /// Lightweight repaint/rebuild signal for live scrub position inside overlay.
  final ValueNotifier<int> _lensTick = ValueNotifier<int>(0);

  bool _scrubbing = false;
  int? _activePointer;
  final Set<int> _downPointers = <int>{};
  bool _globalRouteAttached = false;
  int _overlayEpoch = 0;

  double _scrubRatio = 0.0;
  double _startRatio = 0.0;
  double _originGlobalY = 0.0;
  double _lastGlobalX = 0.0;
  double _thumbGlobalX = 0.0;
  double _cachedBarTopY = 0.0;
  _ScrubPrecision _precision = _ScrubPrecision.standard;
  int _lastHapticSecond = -1;

  // Holds the target ratio briefly after seek so the bar does not flash back
  // while the audio engine applies the seek asynchronously.
  double? _pendingSeekRatio;
  Timer? _pendingSeekTimer;
  Timer? _removeFallbackTimer;

  OverlayEntry? _lensOverlay;

  static const double _lensW = 276.0;
  static const double _lensH = 84.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _scrubbing) {
      _endScrub(commit: false);
    }
  }

  @override
  void deactivate() {
    _scrubbing = false;
    _activePointer = null;
    _downPointers.clear();
    _detachGlobalPointerRoute();
    _removeLensImmediately();
    super.deactivate();
  }

  void _attachGlobalPointerRoute() {
    if (_globalRouteAttached) return;
    _globalRouteAttached = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(
      _handleGlobalPointerEvent,
    );
  }

  void _detachGlobalPointerRoute() {
    if (!_globalRouteAttached) return;
    _globalRouteAttached = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _handleGlobalPointerEvent,
    );
  }

  void _handleGlobalPointerEvent(PointerEvent event) {
    if (event is PointerUpEvent) {
      _downPointers.remove(event.pointer);
      if (!_scrubbing) return;
      if (_activePointer != null &&
          event.pointer != _activePointer &&
          _downPointers.isNotEmpty) {
        return;
      }
      scheduleMicrotask(() {
        if (mounted && _scrubbing) {
          _endScrub(commit: true);
        }
      });
    } else if (event is PointerCancelEvent) {
      _downPointers.remove(event.pointer);
      if (!_scrubbing) return;
      if (_activePointer != null &&
          event.pointer != _activePointer &&
          _downPointers.isNotEmpty) {
        return;
      }
      scheduleMicrotask(() {
        if (mounted && _scrubbing) {
          _endScrub(commit: false);
        }
      });
    }
  }

  double get _liveRatio {
    final totalMs = widget.duration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (widget.position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  double get _displayRatio {
    if (_scrubbing) return _scrubRatio;
    if (_pendingSeekRatio != null) return _pendingSeekRatio!;
    return _liveRatio;
  }

  @override
  void didUpdateWidget(covariant DockProgressScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pendingSeekRatio != null &&
        (_liveRatio - _pendingSeekRatio!).abs() < 0.025) {
      _clearPendingSeek();
    }
    if (widget.duration != oldWidget.duration && _scrubbing) {
      _endScrub(commit: false);
    }
  }

  void _clearPendingSeek() {
    _pendingSeekTimer?.cancel();
    _pendingSeekTimer = null;
    _pendingSeekRatio = null;
  }

  RenderBox? _trackBox() {
    final obj = _trackKey.currentContext?.findRenderObject();
    return obj is RenderBox && obj.hasSize ? obj : null;
  }

  double _ratioForGlobalX(double globalX) {
    final box = _trackBox();
    if (box == null || box.size.width <= 0) return _displayRatio;
    final local = box.globalToLocal(Offset(globalX, 0));
    return (local.dx / box.size.width).clamp(0.0, 1.0);
  }

  double _globalXForRatio(double ratio) {
    final box = _trackBox();
    if (box == null || box.size.width <= 0) return _thumbGlobalX;
    final topLeft = box.localToGlobal(Offset.zero);
    return topLeft.dx + box.size.width * ratio.clamp(0.0, 1.0);
  }

  double _targetLensLeft(double anchorX) {
    final screenW = MediaQuery.sizeOf(context).width;
    return (anchorX - _lensW / 2)
        .clamp(12.0, math.max(12.0, screenW - _lensW - 12.0))
        .toDouble();
  }

  _ScrubPrecision _precisionForGlobalY(double globalY) {
    final lift = (_originGlobalY - globalY).clamp(0.0, 160.0);
    if (lift >= 68) return _ScrubPrecision.ultraFine;
    if (lift >= 26) return _ScrubPrecision.fine;
    return _ScrubPrecision.standard;
  }

  void _beginScrub(Offset globalPosition) {
    if (_scrubbing || widget.duration.inMilliseconds <= 0) return;
    final sys = MediaQuery.systemGestureInsetsOf(context);
    final screenW = MediaQuery.sizeOf(context).width;
    if ((sys.left > 0 && globalPosition.dx <= sys.left) ||
        (sys.right > 0 && globalPosition.dx >= screenW - sys.right)) {
      return;
    }
    _clearPendingSeek();
    _removeFallbackTimer?.cancel();
    _removeFallbackTimer = null;
    _overlayEpoch++;

    final motion = MotionTheme.of(context);
    final initial = _ratioForGlobalX(globalPosition.dx);
    final anchorX = _globalXForRatio(initial);
    final targetLeft = _targetLensLeft(anchorX);
    final box = _trackBox();
    if (box != null) {
      _cachedBarTopY = box.localToGlobal(Offset.zero).dy;
    }

    final wasVisible = _lensOverlay != null;
    setState(() {
      _scrubbing = true;
      _startRatio = _liveRatio;
      _scrubRatio = initial;
      _originGlobalY = globalPosition.dy;
      _lastGlobalX = globalPosition.dx;
      _thumbGlobalX = anchorX;
      _precision = _ScrubPrecision.standard;
      _lastHapticSecond = _targetDuration(initial).inSeconds;
    });

    if (!wasVisible) {
      _lensLeftMotion.jumpTo(targetLeft);
      _windowSecMotion.jumpTo(_ScrubPrecision.standard.windowSeconds);
    } else {
      _lensLeftMotion.animateTo(
        targetLeft,
        scene: MotionScene.liquidGlass,
        theme: motion,
      );
      _windowSecMotion.animateTo(
        _ScrubPrecision.standard.windowSeconds,
        scene: MotionScene.liquidGlass,
        theme: motion,
      );
    }

    _ensureLensOverlay();
    _lensMotion.animateTo(1.0, scene: MotionScene.liquidGlass, theme: motion);
    _opacityCtrl.animateTo(
      1.0,
      duration: motion.isReduced
          ? Duration.zero
          : motion.duration(const Duration(milliseconds: 140)),
      curve: MotionCurves.effects,
    );
    _lensTick.value++;
    _attachGlobalPointerRoute();
    HapticFeedback.selectionClick();
  }

  void _updateScrub(Offset globalPosition) {
    if (!_scrubbing) return;
    final box = _trackBox();
    final trackW = box?.size.width ?? 0;
    if (trackW <= 0) return;
    _cachedBarTopY = box!.localToGlobal(Offset.zero).dy;

    final motion = MotionTheme.of(context);
    final nextPrecision = _precisionForGlobalY(globalPosition.dy);
    final precisionChanged = nextPrecision != _precision;

    double nextRatio;
    if (nextPrecision == _ScrubPrecision.standard &&
        _precision == _ScrubPrecision.standard) {
      nextRatio = _ratioForGlobalX(globalPosition.dx);
    } else {
      final dx = globalPosition.dx - _lastGlobalX;
      nextRatio = (_scrubRatio + (dx * nextPrecision.sensitivity) / trackW)
          .clamp(0.0, 1.0);
    }

    _lastGlobalX = globalPosition.dx;
    _precision = nextPrecision;
    _scrubRatio = nextRatio;
    _thumbGlobalX = _globalXForRatio(nextRatio);

    final targetLeft = _targetLensLeft(_thumbGlobalX);
    if (motion.isReduced) {
      _lensLeftMotion.jumpTo(targetLeft);
    } else {
      _lensLeftMotion.animateTo(
        targetLeft,
        scene: MotionScene.navSwitch,
        theme: motion,
      );
    }

    if (precisionChanged) {
      HapticFeedback.selectionClick();
      if (motion.isReduced) {
        _windowSecMotion.jumpTo(nextPrecision.windowSeconds);
      } else {
        _windowSecMotion.animateTo(
          nextPrecision.windowSeconds,
          scene: MotionScene.liquidGlass,
          theme: motion,
        );
      }
    } else {
      final sec = _targetDuration(nextRatio).inSeconds;
      if (nextPrecision != _ScrubPrecision.standard &&
          sec != _lastHapticSecond) {
        _lastHapticSecond = sec;
        HapticFeedback.selectionClick();
      }
    }

    _lensTick.value++;
  }

  void _endScrub({required bool commit}) {
    _detachGlobalPointerRoute();
    _activePointer = null;
    _downPointers.clear();
    if (!_scrubbing) {
      if (_lensOverlay != null && _opacityCtrl.value <= 0.01) {
        _removeLensImmediately();
      }
      return;
    }

    final targetRatio = _scrubRatio;
    final targetDuration = _targetDuration(targetRatio);
    final epoch = ++_overlayEpoch;
    final motion = mounted ? MotionTheme.maybeOf(context) : const MotionThemeData();

    setState(() {
      _scrubbing = false;
      _precision = _ScrubPrecision.standard;
      if (commit) {
        _pendingSeekRatio = targetRatio;
      }
    });

    if (commit) {
      _pendingSeekTimer?.cancel();
      _pendingSeekTimer = Timer(const Duration(milliseconds: 500), () {
        if (mounted && _pendingSeekRatio != null) {
          setState(() => _pendingSeekRatio = null);
        }
      });
      HapticFeedback.lightImpact();
      widget.onSeek(targetDuration);
    }

    if (motion.isReduced) {
      _lensMotion.jumpTo(0.0);
      _opacityCtrl.value = 0.0;
      _removeLensImmediately();
      return;
    }

    final exitDuration = motion.duration(const Duration(milliseconds: 170));
    final spatialFuture = _lensMotion.animateTo(
      0.0,
      scene: MotionScene.dialog,
      theme: motion,
    );
    final opacityFuture = _opacityCtrl.animateTo(
      0.0,
      duration: exitDuration,
      curve: MotionCurves.effectsFast,
    );

    void finishIfCurrent() {
      if (!mounted || epoch != _overlayEpoch || _scrubbing) return;
      _removeLensImmediately();
    }

    Future.wait([
      spatialFuture.orCancel.catchError((_) {}),
      opacityFuture.orCancel.catchError((_) {}),
    ]).whenComplete(finishIfCurrent);

    _removeFallbackTimer?.cancel();
    _removeFallbackTimer = Timer(
      exitDuration + const Duration(milliseconds: 220),
      finishIfCurrent,
    );
  }

  Duration _targetDuration(double ratio) {
    final totalMs = widget.duration.inMilliseconds;
    if (totalMs <= 0) return Duration.zero;
    return Duration(milliseconds: (totalMs * ratio.clamp(0.0, 1.0)).round());
  }

  void _ensureLensOverlay() {
    if (!mounted || _lensOverlay != null) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final scope = context.getInheritedWidgetOfExactType<Md3eGlassScope>();
    final level = scope?.level ?? LiquidGlassLevel.standard;
    final tint = scope?.tint ?? 0.45;
    final motion = MotionTheme.of(context);
    final capturedThemes = InheritedTheme.capture(
      from: context,
      to: overlay.context,
    );

    _lensOverlay = OverlayEntry(
      builder: (_) => capturedThemes.wrap(
        MotionTheme(
          data: motion,
          child: Md3eGlassScope(
            level: level,
            tint: tint,
            child: _buildAnimatedLensOverlay(),
          ),
        ),
      ),
    );
    overlay.insert(_lensOverlay!);
  }

  void _removeLensImmediately() {
    _removeFallbackTimer?.cancel();
    _removeFallbackTimer = null;
    _lensOverlay?.remove();
    _lensOverlay?.dispose();
    _lensOverlay = null;
  }

  Widget _buildAnimatedLensOverlay() {
    final listenable = Listenable.merge([
      _lensMotion.animation,
      _opacityCtrl,
      _lensLeftMotion.animation,
      _windowSecMotion.animation,
      _lensTick,
    ]);

    return AnimatedBuilder(
      animation: listenable,
      builder: (overlayCtx, _) {
        if (!mounted) return const SizedBox.shrink();
        final media = MediaQuery.of(overlayCtx);
        final topInset = media.padding.top;
        final motion = MotionTheme.of(overlayCtx);

        final p = _lensMotion.value;
        final opacity = _opacityCtrl.value.clamp(0.0, 1.0);
        if (opacity <= 0.001 && !_scrubbing) {
          return const SizedBox.shrink();
        }

        final left = _lensLeftMotion.value.clamp(
          12.0,
          math.max(12.0, media.size.width - _lensW - 12.0),
        ).toDouble();
        final baseTop = (_cachedBarTopY - _lensH - 34.0)
            .clamp(
              topInset + 12.0,
              math.max(topInset + 12.0, media.size.height - _lensH - 24.0),
            )
            .toDouble();

        // Elastic liquid-glass rise + velocity-coupled stretch & gentle tilt.
        final vel = motion.isReduced ? 0.0 : _lensLeftMotion.velocity;
        final fluidFactor = motion.isFluid ? 1.0 : 0.55;
        final normalizedVel = (vel / 900.0).clamp(-1.0, 1.0);
        final stretch = normalizedVel.abs() * 0.032 * fluidFactor;
        final tiltRad = normalizedVel * 0.032 * fluidFactor;

        final scaleX = (0.80 + 0.20 * p + stretch).clamp(0.65, 1.12);
        final scaleY = (0.74 + 0.26 * p - stretch * 0.45).clamp(0.60, 1.12);
        final dy = (1.0 - p) * 18.0;

        final target = _targetDuration(_scrubRatio);
        final deltaSec =
            target.inSeconds - _targetDuration(_startRatio).inSeconds;
        final deltaText = deltaSec == 0
            ? '当前位置'
            : '${deltaSec > 0 ? '+' : ''}${deltaSec}s';

        return Positioned(
          left: left,
          top: baseTop,
          width: _lensW,
          child: IgnorePointer(
            child: Opacity(
              opacity: opacity,
              child: Transform.translate(
                offset: Offset(0, dy),
                child: Transform(
                  alignment: Alignment.bottomCenter,
                  transform: Matrix4.identity()
                    ..rotateZ(tiltRad)
                    ..scaleByDouble(scaleX, scaleY, 1.0, 1.0),
                  child: Material(
                    type: MaterialType.transparency,
                    child: _DockMagnifierLens(
                      key: const ValueKey('dock-progress-magnifier-lens'),
                      position: target,
                      duration: widget.duration,
                      windowSec: _windowSecMotion.value.clamp(6.0, 48.0),
                      deltaText: deltaText,
                      precision: _precision,
                      color: widget.color,
                      trackColor: widget.trackColor,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _detachGlobalPointerRoute();
    _removeLensImmediately();
    _pendingSeekTimer?.cancel();
    _lensMotion.dispose();
    _opacityCtrl.dispose();
    _lensLeftMotion.dispose();
    _windowSecMotion.dispose();
    _lensTick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canScrub = widget.duration.inMilliseconds > 0;
    final barListenable = Listenable.merge([
      _lensMotion.animation,
      _opacityCtrl,
      _lensTick,
    ]);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: canScrub
          ? (e) {
              _downPointers.add(e.pointer);
              if (!_scrubbing) {
                _activePointer = e.pointer;
              }
            }
          : null,
      onPointerUp: (e) {
        _downPointers.remove(e.pointer);
        if (_activePointer == e.pointer ||
            _activePointer == null ||
            _downPointers.isEmpty) {
          scheduleMicrotask(() {
            if (mounted && _scrubbing) {
              _endScrub(commit: true);
            } else if (_downPointers.isEmpty) {
              _activePointer = null;
            }
          });
        }
      },
      onPointerCancel: (e) {
        _downPointers.remove(e.pointer);
        if (_activePointer == e.pointer ||
            _activePointer == null ||
            _downPointers.isEmpty) {
          scheduleMicrotask(() {
            if (mounted && _scrubbing) {
              _endScrub(commit: false);
            } else if (_downPointers.isEmpty) {
              _activePointer = null;
            }
          });
        }
      },
      child: GestureDetector(
        key: const ValueKey('dock-progress-scrubber'),
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: canScrub
            ? (d) => _beginScrub(d.globalPosition)
            : null,
        onHorizontalDragUpdate: canScrub
            ? (d) => _updateScrub(d.globalPosition)
            : null,
        onHorizontalDragEnd: canScrub ? (_) => _endScrub(commit: true) : null,
        onHorizontalDragCancel: canScrub
            ? () => _endScrub(commit: false)
            : null,
        onLongPressStart: canScrub
            ? (d) => _beginScrub(d.globalPosition)
            : null,
        onLongPressMoveUpdate: canScrub
            ? (d) => _updateScrub(d.globalPosition)
            : null,
        onLongPressEnd: canScrub ? (_) => _endScrub(commit: true) : null,
        onLongPressUp: canScrub ? () => _endScrub(commit: true) : null,
        onLongPressCancel: canScrub ? () => _endScrub(commit: false) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
          child: AnimatedBuilder(
            animation: barListenable,
            builder: (context, _) {
              final ratio = _displayRatio;
              final fade = _opacityCtrl.value.clamp(0.0, 1.0);
              final springExpand = _lensMotion.value.clamp(0.0, 1.15);
              return SizedBox(
                key: _trackKey,
                height: 14.0,
                width: double.infinity,
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    Opacity(
                      opacity: (1.0 - fade).clamp(0.0, 1.0),
                      child: Md3eWavyProgressIndicator(
                        value: ratio,
                        height: 7,
                        animate: widget.isPlaying && !_scrubbing && fade < 0.05,
                        color: widget.color,
                        trackColor: widget.trackColor,
                      ),
                    ),
                    if (fade > 0.01)
                      Opacity(
                        opacity: fade,
                        child: CustomPaint(
                          size: const Size(double.infinity, 14.0),
                          painter: _ExpandedScrubBarPainter(
                            ratio: ratio,
                            expand: springExpand,
                            activeColor: widget.color,
                            trackColor: widget.trackColor,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ExpandedScrubBarPainter extends CustomPainter {
  final double ratio;
  final double expand;
  final Color activeColor;
  final Color trackColor;

  _ExpandedScrubBarPainter({
    required this.ratio,
    required this.expand,
    required this.activeColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final clampedExpand = expand.clamp(0.0, 1.15);
    final barH = (3.2 + 3.0 * clampedExpand).clamp(2.8, 7.0);
    final r = Radius.circular(barH / 2);
    final fillX = ratio.clamp(0.0, 1.0) * size.width;

    final trackPaint = Paint()..color = trackColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, cy - barH / 2, size.width, barH),
        r,
      ),
      trackPaint,
    );

    if (fillX > 0.5) {
      final activePaint = Paint()..color = activeColor;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, cy - barH / 2, fillX, barH),
          r,
        ),
        activePaint,
      );
    }

    final thumbR = (4.2 + 2.4 * clampedExpand).clamp(3.6, 7.4);
    final thumbX = fillX
        .clamp(thumbR, math.max(thumbR, size.width - thumbR))
        .toDouble();
    canvas.drawCircle(
      Offset(thumbX, cy),
      thumbR + 3.0 * clampedExpand,
      Paint()
        ..color = activeColor.withAlpha(
          (52 * clampedExpand.clamp(0.0, 1.0)).round(),
        ),
    );
    canvas.drawCircle(
      Offset(thumbX, cy),
      thumbR,
      Paint()..color = activeColor,
    );
    canvas.drawCircle(
      Offset(thumbX, cy),
      thumbR * 0.44,
      Paint()..color = Colors.white.withAlpha(230),
    );
  }

  @override
  bool shouldRepaint(covariant _ExpandedScrubBarPainter old) =>
      old.ratio != ratio ||
      old.expand != expand ||
      old.activeColor != activeColor ||
      old.trackColor != trackColor;
}

class _DockMagnifierLens extends StatelessWidget {
  final Duration position;
  final Duration duration;
  final double windowSec;
  final String deltaText;
  final _ScrubPrecision precision;
  final Color color;
  final Color trackColor;

  const _DockMagnifierLens({
    super.key,
    required this.position,
    required this.duration,
    required this.windowSec,
    required this.deltaText,
    required this.precision,
    required this.color,
    required this.trackColor,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final motion = MotionTheme.of(context);
    final badgeText = precision.badge ?? deltaText;
    final isFine = precision != _ScrubPrecision.standard;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(isDark ? 110 : 42),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Md3eLiquidGlass(
        borderRadius: BorderRadius.circular(22),
        blurSigma: 24,
        opacity: isDark ? 0.82 : 0.88,
        tintColor: Color.alphaBlend(
          color.withAlpha(isFine ? 28 : 14),
          cs.surfaceContainerHigh,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: formatDockDuration(position),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: color,
                              decoration: TextDecoration.none,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          TextSpan(
                            text: ' / ${formatDockDuration(duration)}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurfaceVariant,
                              decoration: TextDecoration.none,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedContainer(
                    duration: motion.effectsFast,
                    curve: MotionCurves.effects,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: isFine
                          ? color.withAlpha(38)
                          : cs.onSurface.withAlpha(18),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: AnimatedSwitcher(
                      duration: motion.effectsFast,
                      switchInCurve: MotionCurves.effects,
                      switchOutCurve: MotionCurves.effectsFast,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(
                          scale: Tween<double>(
                            begin: 0.90,
                            end: 1.0,
                          ).animate(anim),
                          child: child,
                        ),
                      ),
                      child: Text(
                        badgeText,
                        key: ValueKey(precision.badge ?? 'delta'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isFine ? color : cs.onSurfaceVariant,
                          decoration: TextDecoration.none,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  height: 36,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _MagnifiedTimelinePainter(
                      positionSec: position.inMilliseconds / 1000.0,
                      durationSec: math.max(
                        0.1,
                        duration.inMilliseconds / 1000.0,
                      ),
                      windowSec: windowSec,
                      activeColor: color,
                      trackColor: trackColor,
                      tickColor: cs.onSurfaceVariant.withAlpha(155),
                      labelColor: cs.onSurfaceVariant.withAlpha(185),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MagnifiedTimelinePainter extends CustomPainter {
  final double positionSec;
  final double durationSec;
  final double windowSec;
  final Color activeColor;
  final Color trackColor;
  final Color tickColor;
  final Color labelColor;

  _MagnifiedTimelinePainter({
    required this.positionSec,
    required this.durationSec,
    required this.windowSec,
    required this.activeColor,
    required this.trackColor,
    required this.tickColor,
    required this.labelColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final effectiveWindow = math.min(
      math.max(6.0, durationSec * 0.45),
      windowSec,
    );
    final pxPerSec = size.width / effectiveWindow;
    final centerX = size.width / 2;
    const trackY = 12.0;
    const trackH = 6.0;
    const radius = Radius.circular(3.0);

    double secToX(double sec) => centerX + (sec - positionSec) * pxPerSec;

    final startX = secToX(0.0).clamp(-12.0, size.width + 12.0);
    final endX = secToX(durationSec).clamp(-12.0, size.width + 12.0);
    final clampedStart = math.max(0.0, startX);
    final clampedEnd = math.min(size.width, endX);

    if (clampedEnd > clampedStart) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            clampedStart,
            trackY - trackH / 2,
            clampedEnd - clampedStart,
            trackH,
          ),
          radius,
        ),
        Paint()..color = trackColor,
      );
    }

    final playedEnd = centerX.clamp(clampedStart, clampedEnd);
    if (playedEnd > clampedStart) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            clampedStart,
            trackY - trackH / 2,
            playedEnd - clampedStart,
            trackH,
          ),
          radius,
        ),
        Paint()..color = activeColor,
      );
    }

    final majorStep = effectiveWindow <= 14 ? 5 : 10;
    final minorStep = effectiveWindow <= 14 ? 1 : 2;
    final minVisibleSec = math.max(
      0,
      (positionSec - effectiveWindow / 2).floor(),
    );
    final maxVisibleSec = math.min(
      durationSec.ceil(),
      (positionSec + effectiveWindow / 2).ceil(),
    );
    final firstTick = (minVisibleSec ~/ minorStep) * minorStep;

    final tickPaint = Paint()
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    for (var s = firstTick; s <= maxVisibleSec; s += minorStep) {
      if (s < 0 || s > durationSec) continue;
      final x = secToX(s.toDouble());
      if (x < 4 || x > size.width - 4) continue;
      final isMajor = s % majorStep == 0;
      final edgeFade = (1.0 - ((x - centerX).abs() / (size.width * 0.52)))
          .clamp(0.15, 1.0);
      tickPaint.color = (s <= positionSec ? activeColor : tickColor).withAlpha(
        ((isMajor ? 210 : 120) * edgeFade).round(),
      );
      canvas.drawLine(
        Offset(x, trackY + 6),
        Offset(x, trackY + (isMajor ? 11.5 : 9.0)),
        tickPaint,
      );

      if (isMajor && (x - centerX).abs() > 16) {
        final tp = TextPainter(
          text: TextSpan(
            text: formatDockDuration(Duration(seconds: s)),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: labelColor.withAlpha((200 * edgeFade).round()),
              decoration: TextDecoration.none,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final labelX = (x - tp.width / 2).clamp(2.0, size.width - tp.width - 2);
        tp.paint(canvas, Offset(labelX, trackY + 12.5));
      }
    }

    canvas.drawCircle(
      Offset(centerX, trackY),
      8.5,
      Paint()..color = activeColor.withAlpha(46),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(centerX, trackY), width: 3.4, height: 18),
        const Radius.circular(2),
      ),
      Paint()..color = activeColor,
    );
    canvas.drawCircle(
      Offset(centerX, trackY),
      3.8,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _MagnifiedTimelinePainter old) =>
      old.positionSec != positionSec ||
      old.durationSec != durationSec ||
      old.windowSec != windowSec ||
      old.activeColor != activeColor ||
      old.trackColor != trackColor;
}
