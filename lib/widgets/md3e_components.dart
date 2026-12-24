import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Material 3 Expressive (MD3E) spring curve backed by Flutter's real
/// [SpringSimulation].
class Md3eSpringCurve extends Curve {
  final SpringSimulation _sim;
  final double _durationSeconds;

  Md3eSpringCurve({
    double stiffness = 500,
    double dampingRatio = 0.80,
    double mass = 1.0,
    double durationSeconds = 0.42,
  }) : _durationSeconds = durationSeconds,
       _sim = SpringSimulation(
         SpringDescription.withDampingRatio(
           mass: mass,
           stiffness: stiffness,
           ratio: dampingRatio,
         ),
         0.0,
         1.0,
         0.0,
       );

  @override
  double transformInternal(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    return _sim.x(t * _durationSeconds);
  }
}

/// Centralized MD3E motion tokens:
/// - Spatial: elastic spring (dampingRatio ~0.78-0.82) for movement, scale & shape morphing.
/// - Effects: critically damped (dampingRatio = 1.0) for color & opacity with zero overshoot.
abstract final class Md3eMotion {
  static final Curve spatialFast = Md3eSpringCurve(
    stiffness: 700,
    dampingRatio: 0.80,
    durationSeconds: 0.32,
  );
  static final Curve spatialDefault = Md3eSpringCurve(
    stiffness: 460,
    dampingRatio: 0.78,
    durationSeconds: 0.42,
  );
  static final Curve effectsFast = Md3eSpringCurve(
    stiffness: 900,
    dampingRatio: 1.0,
    durationSeconds: 0.18,
  );
  static final Curve effectsDefault = Md3eSpringCurve(
    stiffness: 550,
    dampingRatio: 1.0,
    durationSeconds: 0.24,
  );

  static const Duration spatialFastDuration = Duration(milliseconds: 300);
  static const Duration spatialDuration = Duration(milliseconds: 400);
  static const Duration effectsDuration = Duration(milliseconds: 220);

  /// Shape-morphing [WidgetStateProperty] for buttons:
  /// Pill at rest, morphing to compact rounded rectangle (12dp) when pressed.
  static WidgetStateProperty<OutlinedBorder> morphingButtonShape({
    bool compact = false,
    double compactRadius = 12,
  }) {
    final rest = compact
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(compactRadius),
          )
        : const StadiumBorder();
    final active = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(compact ? 8 : 12),
    );
    return WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.pressed) ||
          states.contains(WidgetState.selected)) {
        return active;
      }
      return rest;
    });
  }
}

/// Option descriptor for [Md3eConnectedButtonGroup].
class Md3eSegment<T> {
  final T value;
  final String label;
  final IconData? icon;
  final String? tooltip;

  const Md3eSegment({
    required this.value,
    required this.label,
    this.icon,
    this.tooltip,
  });
}

/// MD3E Connected Button Group:
/// Adjacent inner corners use tight 6dp radii, outer corners use pill radii,
/// and the selected segment morphs smoothly to a full pill with spring physics.
class Md3eConnectedButtonGroup<T> extends StatelessWidget {
  final List<Md3eSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onSelected;
  final bool dense;

  const Md3eConnectedButtonGroup({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = reduced ? Duration.zero : Md3eMotion.spatialFastDuration;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(segments.length, (i) {
          final seg = segments[i];
          final isSelected = seg.value == selected;
          final isFirst = i == 0;
          final isLast = i == segments.length - 1;

          final BorderRadius radius;
          if (isSelected) {
            radius = BorderRadius.circular(999);
          } else {
            const outer = Radius.circular(999);
            const inner = Radius.circular(6);
            radius = BorderRadius.only(
              topLeft: isFirst ? outer : inner,
              bottomLeft: isFirst ? outer : inner,
              topRight: isLast ? outer : inner,
              bottomRight: isLast ? outer : inner,
            );
          }

          final button = AnimatedContainer(
            duration: duration,
            curve: Md3eMotion.spatialFast,
            decoration: BoxDecoration(
              color: isSelected
                  ? cs.secondaryContainer
                  : cs.surfaceContainerHigh,
              borderRadius: radius,
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: radius,
                onTap: () => onSelected(seg.value),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: dense ? 12 : 16,
                    vertical: dense ? 7 : 10,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (seg.icon != null) ...[
                        Icon(
                          seg.icon,
                          size: dense ? 15 : 17,
                          color: isSelected
                              ? cs.onSecondaryContainer
                              : cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        seg.label,
                        style: TextStyle(
                          fontSize: dense ? 12.5 : 13.5,
                          fontWeight: isSelected
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: isSelected
                              ? cs.onSecondaryContainer
                              : cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          return Padding(
            padding: EdgeInsets.only(right: isLast ? 0 : 3),
            child: seg.tooltip != null
                ? Tooltip(message: seg.tooltip!, child: button)
                : button,
          );
        }),
      ),
    );
  }
}

/// MD3E Split Button:
/// Primary pill-left action tightly paired (2dp gap, 4dp inner radius) with
/// a trailing secondary action / menu trigger button.
class Md3eSplitButton extends StatelessWidget {
  final Widget icon;
  final String label;
  final VoidCallback? onPressed;
  final Widget trailingIcon;
  final String trailingTooltip;
  final VoidCallback? onTrailingPressed;
  final bool tonal;
  final bool expand;

  const Md3eSplitButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.trailingIcon,
    required this.trailingTooltip,
    required this.onTrailingPressed,
    this.tonal = false,
    this.expand = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = tonal ? cs.secondaryContainer : cs.primary;
    final fg = tonal ? cs.onSecondaryContainer : cs.onPrimary;

    const leftRadius = BorderRadius.only(
      topLeft: Radius.circular(999),
      bottomLeft: Radius.circular(999),
      topRight: Radius.circular(4),
      bottomRight: Radius.circular(4),
    );
    const rightRadius = BorderRadius.only(
      topLeft: Radius.circular(4),
      bottomLeft: Radius.circular(4),
      topRight: Radius.circular(999),
      bottomRight: Radius.circular(999),
    );

    final primary = Material(
      color: bg,
      borderRadius: leftRadius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTheme(
                data: IconThemeData(color: fg, size: 18),
                child: icon,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (expand) Expanded(child: primary) else primary,
        const SizedBox(width: 2),
        Tooltip(
          message: trailingTooltip,
          child: Material(
            color: bg,
            borderRadius: rightRadius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTrailingPressed,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 11,
                ),
                child: IconTheme(
                  data: IconThemeData(color: fg, size: 18),
                  child: trailingIcon,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Destination entry for [Md3eFloatingToolbar].
class Md3eToolbarItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool showBadge;

  const Md3eToolbarItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.showBadge = false,
  });
}

/// MD3E Floating Toolbar:
/// Hovers cleanly above the bottom edge in a StadiumBorder pill container
/// using `surfaceContainerHigh` with spring-morphing active destination pills.
class Md3eFloatingToolbar extends StatelessWidget {
  final List<Md3eToolbarItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const Md3eFloatingToolbar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = reduced ? Duration.zero : Md3eMotion.spatialFastDuration;
    final narrow = MediaQuery.sizeOf(context).width < 380;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
        child: Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Material(
              color: cs.surfaceContainerHigh,
              elevation: 4,
              shadowColor: cs.shadow.withAlpha(55),
              shape: StadiumBorder(
                side: BorderSide(color: cs.outlineVariant.withAlpha(90)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(items.length, (i) {
                    final item = items[i];
                    final selected = i == selectedIndex;
                    final iconWidget = Badge(
                      isLabelVisible: item.showBadge,
                      backgroundColor: cs.primary,
                      child: Icon(
                        selected ? item.selectedIcon : item.icon,
                        size: 21,
                        color: selected
                            ? cs.onSecondaryContainer
                            : cs.onSurfaceVariant,
                      ),
                    );

                    return Flexible(
                      flex: selected ? 2 : 1,
                      child: Tooltip(
                        message: item.label,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => onSelected(i),
                          child: AnimatedContainer(
                            duration: duration,
                            curve: Md3eMotion.spatialFast,
                            padding: EdgeInsets.symmetric(
                              horizontal: selected ? (narrow ? 10 : 14) : 10,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? cs.secondaryContainer
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(
                                selected ? 999 : 14,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                iconWidget,
                                if (selected && !narrow) ...[
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      item.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: cs.onSecondaryContainer,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// MD3E Wavy Progress Indicator drawn with a custom sine-wave [CustomPainter].
class Md3eWavyProgressIndicator extends StatefulWidget {
  final double? value;
  final Color? color;
  final Color? trackColor;
  final double height;
  final bool animate;

  const Md3eWavyProgressIndicator({
    super.key,
    this.value,
    this.color,
    this.trackColor,
    this.height = 10,
    this.animate = true,
  });

  @override
  State<Md3eWavyProgressIndicator> createState() =>
      _Md3eWavyProgressIndicatorState();
}

class _Md3eWavyProgressIndicatorState extends State<Md3eWavyProgressIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant Md3eWavyProgressIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final active =
        widget.animate && !reduced && (widget.value == null || widget.value! > 0);
    if (active) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else if (_ctrl.isAnimating) {
      _ctrl.stop(canceled: false);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final activeColor = widget.color ?? cs.primary;
    final bgTrack = widget.trackColor ?? cs.surfaceContainerHighest;

    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          return CustomPaint(
            painter: _WavyProgressPainter(
              value: widget.value,
              phase: _ctrl.value * 2 * math.pi,
              activeColor: activeColor,
              trackColor: bgTrack,
            ),
          );
        },
      ),
    );
  }
}

class _WavyProgressPainter extends CustomPainter {
  final double? value;
  final double phase;
  final Color activeColor;
  final Color trackColor;

  _WavyProgressPainter({
    required this.value,
    required this.phase,
    required this.activeColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final strokeWidth = (size.height * 0.34).clamp(2.5, 4.5);
    final amp = (size.height - strokeWidth) * 0.42;

    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(0, cy), Offset(size.width, cy), trackPaint);

    final startX = value == null
        ? ((phase / (2 * math.pi)) * size.width * 0.85) - size.width * 0.25
        : 0.0;
    final endX = value == null
        ? startX + size.width * 0.42
        : (value!.clamp(0.0, 1.0) * size.width);

    final clampedStart = startX.clamp(0.0, size.width);
    final clampedEnd = endX.clamp(0.0, size.width);
    if (clampedEnd - clampedStart < 2) return;

    final path = Path();
    const wavelength = 24.0;
    for (double x = clampedStart; x <= clampedEnd; x += 2.0) {
      final y = cy + math.sin((x / wavelength) * 2 * math.pi - phase) * amp;
      if (x == clampedStart) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final activePaint = Paint()
      ..color = activeColor
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, activePaint);
  }

  @override
  bool shouldRepaint(covariant _WavyProgressPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.phase != phase ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.trackColor != trackColor;
}

/// MD3E Expressive Morphing Loading Indicator:
/// Soft scalloped polygon that gently breathes and rotates.
class Md3eMorphingLoader extends StatefulWidget {
  final double size;
  final Color? color;

  const Md3eMorphingLoader({super.key, this.size = 44, this.color});

  @override
  State<Md3eMorphingLoader> createState() => _Md3eMorphingLoaderState();
}

class _Md3eMorphingLoaderState extends State<Md3eMorphingLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!MediaQuery.disableAnimationsOf(context)) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else if (_ctrl.isAnimating) {
      _ctrl.stop(canceled: false);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fill = widget.color ?? cs.primary;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          return CustomPaint(
            painter: _MorphingPolygonPainter(
              progress: _ctrl.value,
              color: fill,
              containerColor: cs.primaryContainer,
            ),
          );
        },
      ),
    );
  }
}

class _MorphingPolygonPainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color containerColor;

  _MorphingPolygonPainter({
    required this.progress,
    required this.color,
    required this.containerColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseR = size.shortestSide * 0.38;
    final angleOffset = progress * 2 * math.pi;
    final wave = math.sin(progress * 4 * math.pi);
    final lobes = 6;
    final amp = baseR * (0.14 + 0.08 * wave);

    final path = Path();
    const steps = 96;
    for (int i = 0; i <= steps; i++) {
      final theta = (i / steps) * 2 * math.pi;
      final r = baseR + math.cos(lobes * theta) * amp;
      final x = center.dx + r * math.cos(theta + angleOffset);
      final y = center.dy + r * math.sin(theta + angleOffset);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();

    canvas.drawCircle(
      center,
      size.shortestSide * 0.48,
      Paint()..color = containerColor.withAlpha(110),
    );
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _MorphingPolygonPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.containerColor != containerColor;
}

/// Emphasized MD3E section header with tight display-like tracking and optional
/// tonal count pill and trailing widget.
class Md3eSectionHeader extends StatelessWidget {
  final String title;
  final String? badge;
  final Widget? trailing;

  const Md3eSectionHeader({
    super.key,
    required this.title,
    this.badge,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Row(
      children: [
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              color: cs.onSurface,
            ),
          ),
        ),
        if (badge != null && badge!.isNotEmpty) ...[
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: cs.tertiaryContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              badge!,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: cs.onTertiaryContainer,
              ),
            ),
          ),
        ],
        const Spacer(),
        ?trailing,
      ],
    );
  }
}
