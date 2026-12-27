import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/common/values/app_theme.dart';
import 'package:mikazsukis_playlist/core/motion/motion.dart';

export 'package:mikazsukis_playlist/common/values/app_theme.dart'
    show AppLayoutMetrics, squircleShape, squircleShapeFromBorderRadius;
export 'package:mikazsukis_playlist/core/motion/motion.dart'
    show Md3eSpringCurve;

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

/// Builds a smooth scalloped cookie / sunny polygon [Path] (MD3E signature shape).
Path buildScallopedPolygonPath(
  Size size, {
  int lobes = 10,
  double depth = 0.085,
  double rotation = 0.0,
}) {
  final cx = size.width / 2;
  final cy = size.height / 2;
  final maxR = size.shortestSide / 2;
  final baseR = maxR * (1.0 - depth);
  final amp = maxR * depth;

  final path = Path();
  const steps = 120;
  for (int i = 0; i <= steps; i++) {
    final theta = (i / steps) * 2 * math.pi;
    final r = baseR + math.cos(lobes * theta) * amp;
    final x = cx + r * math.cos(theta + rotation);
    final y = cy + r * math.sin(theta + rotation);
    if (i == 0) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
  }
  path.close();
  return path;
}

class _ScallopedClipper extends CustomClipper<Path> {
  final int lobes;
  final double depth;
  final double rotation;

  const _ScallopedClipper({
    this.lobes = 10,
    this.depth = 0.085,
    this.rotation = 0.0,
  });

  @override
  Path getClip(Size size) => buildScallopedPolygonPath(
    size,
    lobes: lobes,
    depth: depth,
    rotation: rotation,
  );

  @override
  bool shouldReclip(covariant _ScallopedClipper oldClipper) =>
      oldClipper.lobes != lobes ||
      oldClipper.depth != depth ||
      oldClipper.rotation != rotation;
}

/// FlClash / MD3E signature scalloped cookie action button (e.g., Play/Pause).
/// Gently rotates when [spinning] is true and squishes with spring physics on tap.
class Md3eCookieButton extends StatefulWidget {
  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final bool spinning;
  final int lobes;

  const Md3eCookieButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 76,
    this.backgroundColor,
    this.foregroundColor,
    this.spinning = false,
    this.lobes = 10,
  });

  @override
  State<Md3eCookieButton> createState() => _Md3eCookieButtonState();
}

class _Md3eCookieButtonState extends State<Md3eCookieButton>
    with SingleTickerProviderStateMixin {
  bool _pressed = false;
  late final AnimationController _spinCtrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncSpin();
  }

  @override
  void didUpdateWidget(covariant Md3eCookieButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spinning != widget.spinning) {
      _syncSpin();
    }
  }

  void _syncSpin() {
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (widget.spinning && !reduced) {
      if (!_spinCtrl.isAnimating) _spinCtrl.repeat();
    } else if (_spinCtrl.isAnimating) {
      _spinCtrl.stop(canceled: false);
    }
  }

  @override
  void dispose() {
    _spinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = widget.backgroundColor ?? cs.primary;
    final fg = widget.foregroundColor ?? cs.onPrimary;

    final button = GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: MotionScale(
        scale: _pressed ? 0.91 : 1.0,
        scene: MotionScene.buttonFeedback,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              AnimatedBuilder(
                animation: _spinCtrl,
                builder: (context, _) {
                  return ClipPath(
                    clipper: _ScallopedClipper(
                      lobes: widget.lobes,
                      depth: 0.085,
                      rotation: _spinCtrl.value * 2 * math.pi,
                    ),
                    child: Material(
                      color: bg,
                      child: InkWell(
                        onTap: widget.onPressed,
                        splashColor: fg.withAlpha(45),
                        child: SizedBox(
                          width: widget.size,
                          height: widget.size,
                        ),
                      ),
                    ),
                  );
                },
              ),
              IgnorePointer(
                child: IconTheme(
                  data: IconThemeData(color: fg, size: widget.size * 0.38),
                  child: widget.icon,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      return Tooltip(message: widget.tooltip!, child: button);
    }
    return button;
  }
}

/// FlClash / MD3E 4-leaf clover organic icon badge (like the `JP` status badge).
class Md3eCloverBadge extends StatelessWidget {
  final Widget child;
  final double size;
  final Color? backgroundColor;
  final Color? foregroundColor;

  const Md3eCloverBadge({
    super.key,
    required this.child,
    this.size = 54,
    this.backgroundColor,
    this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = backgroundColor ?? cs.secondaryContainer;
    final fg = foregroundColor ?? cs.onSecondaryContainer;
    return ClipPath(
      clipper: const _ScallopedClipper(
        lobes: 4,
        depth: 0.13,
        rotation: math.pi / 4,
      ),
      child: Container(
        width: size,
        height: size,
        color: bg,
        alignment: Alignment.center,
        child: IconTheme(
          data: IconThemeData(color: fg, size: size * 0.44),
          child: DefaultTextStyle.merge(
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w800,
              fontSize: size * 0.3,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// FlClash-inspired MD3E surface card (`28dp` radius, clean tonal elevation,
/// optional organic right-side wave backdrop).
class Md3eSurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool showWaveAccent;
  final Color? waveColor;
  final Color? color;

  const Md3eSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.showWaveAccent = false,
    this.waveColor,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface =
        color ?? (isDark ? cs.surfaceContainerLow : cs.surfaceContainerLowest);

    return Container(
      decoration: ShapeDecoration(
        color: surface,
        shape: squircleShape(
          26,
          side: BorderSide(
            color: cs.outlineVariant.withAlpha(isDark ? 60 : 88),
            width: 0.9,
          ),
        ),
        shadows: isDark
            ? const []
            : [
                BoxShadow(
                  color: cs.shadow.withAlpha(12),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (showWaveAccent)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0.88, -0.35),
                      radius: 1.15,
                      colors: [
                        (waveColor ?? cs.primaryContainer).withAlpha(
                          isDark ? 65 : 135,
                        ),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// MD3E Expressive Grouped List:
/// Separates rows with crisp 3dp gaps and gives the first/last items 22dp outer
/// corners and 6dp inner corners (matching Android 16 / Pixel / FlClash MD3E).
class Md3eSegmentedCardList extends StatelessWidget {
  final List<Widget> children;

  const Md3eSegmentedCardList({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tileBg = isDark ? cs.surfaceContainerLow : cs.surfaceContainerLowest;
    final items = children;
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(items.length, (i) {
        final isFirst = i == 0;
        final isLast = i == items.length - 1;
        const outer = Radius.circular(22);
        const inner = Radius.circular(6);
        final radius = BorderRadius.only(
          topLeft: isFirst ? outer : inner,
          topRight: isFirst ? outer : inner,
          bottomLeft: isLast ? outer : inner,
          bottomRight: isLast ? outer : inner,
        );

        return Padding(
          padding: EdgeInsets.only(bottom: isLast ? 0 : 3),
          child: Material(
            color: tileBg,
            shape: squircleShapeFromBorderRadius(
              radius,
              side: BorderSide(
                color: cs.outlineVariant.withAlpha(isDark ? 55 : 85),
                width: 0.9,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: items[i],
          ),
        );
      }),
    );
  }
}

/// Tinted squircle icon badge for MD3E grouped list tiles.
class Md3eIconBadge extends StatelessWidget {
  final IconData icon;
  final Color? backgroundColor;
  final Color? foregroundColor;

  const Md3eIconBadge({
    super.key,
    required this.icon,
    this.backgroundColor,
    this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: 38,
      height: 38,
      decoration: ShapeDecoration(
        color: backgroundColor ?? cs.secondaryContainer,
        shape: squircleShape(13),
      ),
      alignment: Alignment.center,
      child: Icon(
        icon,
        size: 20,
        color: foregroundColor ?? cs.onSecondaryContainer,
      ),
    );
  }
}

/// Option descriptor for [Md3eConnectedButtonGroup] and [Md3eTileSelector].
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

/// FlClash-style chunky icon-above-label tile selector (`规则 / 全局 / 直连`).
/// Selected tile morphs into a vibrant [ColorScheme.primary] full-pill;
/// unselected tiles use soft `surfaceContainerHighest` with 16dp corners.
class Md3eTileSelector<T> extends StatelessWidget {
  final List<Md3eSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onSelected;

  const Md3eTileSelector({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = cs.safePrimaryFill;
    final onFill = contrastingInk(fill);

    return Row(
      children: List.generate(segments.length, (i) {
        final seg = segments[i];
        final isSelected = seg.value == selected;
        final radius = BorderRadius.circular(isSelected ? 999 : 18);

        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: i == segments.length - 1 ? 0 : 8),
            child: MotionPressScale(
              pressedScale: 0.96,
              scene: MotionScene.buttonFeedback,
              child: MotionContainer(
                scene: MotionScene.cardExpand,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: isSelected
                      ? fill
                      : (isDark
                            ? cs.surfaceContainerLow
                            : cs.surfaceContainerLowest),
                  borderRadius: radius,
                  border: isSelected
                      ? null
                      : Border.all(
                          color: cs.outlineVariant.withAlpha(isDark ? 65 : 95),
                        ),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: radius,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    borderRadius: radius,
                    onTap: () {
                      if (!isSelected) HapticFeedback.selectionClick();
                      onSelected(seg.value);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 12,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (seg.icon != null) ...[
                            Icon(
                              seg.icon,
                              size: 20,
                              color: isSelected ? onFill : cs.onSurfaceVariant,
                            ),
                            const SizedBox(height: 5),
                          ],
                          Text(
                            seg.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: isSelected
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color: isSelected ? onFill : cs.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// Unified MD3E physics-morphing choice pill for multi-line wrapped option
/// groups (audio quality, etc.) — matches [Md3eConnectedButtonGroup]'s solid
/// active fill and spring morphing without legacy Material checkmarks.
class Md3eChoicePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const Md3eChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fill = cs.safePrimaryFill;
    final onFill = contrastingInk(fill);
    final radius = BorderRadius.circular(selected ? 999 : 14);

    return MotionPressScale(
      enabled: onTap != null,
      pressedScale: 0.94,
      scene: MotionScene.buttonFeedback,
      child: MotionContainer(
        scene: MotionScene.buttonFeedback,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: selected ? fill : cs.surfaceContainerHigh,
          borderRadius: radius,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? onFill : cs.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// MD3E Connected Button Group:
/// Adjacent inner corners use tight 6dp radii, outer corners use pill radii,
/// and the selected segment morphs smoothly to a full pill with spring physics.
///
/// Automatically fits 2–4 segments cleanly inside narrow bounded widths
/// (preventing card-edge clipping on phones) and strictly clips horizontally
/// scrollable groups (`5+` segments) to their viewport bounds.
class Md3eConnectedButtonGroup<T> extends StatelessWidget {
  final List<Md3eSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onSelected;
  final bool dense;
  final bool expand;

  const Md3eConnectedButtonGroup({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
    this.dense = false,
    this.expand = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fill = cs.safePrimaryFill;
    final onFill = contrastingInk(fill);

    Widget buildSegment(int i, {required bool fitted}) {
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

      final content = Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (seg.icon != null) ...[
            Icon(
              seg.icon,
              size: dense ? 15 : 17,
              color: isSelected ? onFill : cs.onSurfaceVariant,
            ),
            const SizedBox(width: 5),
          ],
          Text(
            seg.label,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: dense ? 12.5 : 13.5,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              color: isSelected ? onFill : cs.onSurfaceVariant,
            ),
          ),
        ],
      );

      final button = MotionPressScale(
        pressedScale: 0.95,
        scene: MotionScene.buttonFeedback,
        child: MotionContainer(
          scene: MotionScene.buttonFeedback,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: isSelected ? fill : cs.surfaceContainerHigh,
            borderRadius: radius,
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              borderRadius: radius,
              onTap: () {
                if (!isSelected) HapticFeedback.selectionClick();
                onSelected(seg.value);
              },
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: fitted ? (dense ? 6 : 8) : (dense ? 12 : 16),
                  vertical: dense ? 7 : 10,
                ),
                child: fitted
                    ? Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: content,
                        ),
                      )
                    : content,
              ),
            ),
          ),
        ),
      );

      final wrapped = Padding(
        padding: EdgeInsets.only(right: isLast ? 0 : 3),
        child: seg.tooltip != null
            ? Tooltip(message: seg.tooltip!, child: button)
            : button,
      );
      return fitted ? Expanded(child: wrapped) : wrapped;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final fitToWidth =
            constraints.hasBoundedWidth &&
            segments.isNotEmpty &&
            (expand || (segments.length <= 4 && constraints.maxWidth <= 440));
        if (fitToWidth) {
          return Row(
            children: List.generate(
              segments.length,
              (i) => buildSegment(i, fitted: true),
            ),
          );
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.hardEdge,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(
              segments.length,
              (i) => buildSegment(i, fitted: false),
            ),
          ),
        );
      },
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
    final fill = cs.safePrimaryFill;
    final bg = tonal ? cs.secondaryContainer : fill;
    final fg = tonal ? cs.onSecondaryContainer : contrastingInk(fill);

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

    final primary = MotionPressScale(
      enabled: onPressed != null,
      pressedScale: 0.96,
      scene: MotionScene.buttonFeedback,
      child: Material(
        color: bg,
        borderRadius: leftRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: leftRadius,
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
      ),
    );

    return Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (expand) Expanded(child: primary) else primary,
        const SizedBox(width: 2),
        MotionPressScale(
          enabled: onTrailingPressed != null,
          pressedScale: 0.94,
          scene: MotionScene.buttonFeedback,
          child: Tooltip(
            message: trailingTooltip,
            child: Material(
              color: bg,
              borderRadius: rightRadius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                borderRadius: rightRadius,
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

/// Inherited scope propagating the user's [LiquidGlassLevel] preference
/// (off / standard / ultra) and continuous tint/frosting factor (`0.0` clear
/// glass .. `1.0` frosted tinted glass) to every [Md3eLiquidGlass] surface.
class Md3eGlassScope extends InheritedWidget {
  final LiquidGlassLevel level;
  final double tint;

  const Md3eGlassScope({
    super.key,
    required this.level,
    this.tint = 0.45,
    required super.child,
  });

  static LiquidGlassLevel levelOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<Md3eGlassScope>()
            ?.level ??
        LiquidGlassLevel.standard;
  }

  static double tintOf(BuildContext context) {
    return (context
                .dependOnInheritedWidgetOfExactType<Md3eGlassScope>()
                ?.tint ??
            0.45)
        .clamp(0.0, 1.0);
  }

  @override
  bool updateShouldNotify(covariant Md3eGlassScope oldWidget) =>
      oldWidget.level != level || oldWidget.tint != tint;
}

/// Liquid-glass frosted surface supporting three quality tiers via
/// [Md3eGlassScope]:
/// - `off`: crisp elevated opaque surface with zero blur overhead.
/// - `standard`: balanced Gaussian blur, translucent tint, and hairline rim.
/// - `ultra`: deep crystalline blur, lighter refraction tint, and dual-layer
///   diagonal specular rim highlight.
class Md3eLiquidGlass extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final double blurSigma;
  final Color? tintColor;
  final double opacity;

  const Md3eLiquidGlass({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.blurSigma = 24.0,
    this.tintColor,
    this.opacity = 0.62,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final level = Md3eGlassScope.levelOf(context);
    final base = tintColor ?? (isDark ? cs.surfaceContainerHigh : cs.surface);

    if (level == LiquidGlassLevel.off) {
      final fallbackShape = squircleShapeFromBorderRadius(
        borderRadius,
        side: BorderSide(
          color: cs.outlineVariant.withAlpha(isDark ? 88 : 118),
          width: 1.0,
        ),
      );
      return RepaintBoundary(
        child: Container(
          decoration: ShapeDecoration(
            color: base,
            shape: fallbackShape,
            shadows: [
              BoxShadow(
                color: cs.shadow.withAlpha(isDark ? 72 : 22),
                blurRadius: 18,
                spreadRadius: -2,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      );
    }

    final isUltra = level == LiquidGlassLevel.ultra;
    final tint = Md3eGlassScope.tintOf(context);
    final topR = borderRadius.topLeft.x;
    final bottomR = borderRadius.bottomLeft.x;
    final isCapsule = topR >= 900.0 && bottomR >= 900.0;
    final LiquidShape shape = isCapsule
        ? const LiquidRoundedRectangle(borderRadius: GlassDefaults.capsuleRadius)
        : topR == bottomR
        ? LiquidRoundedSuperellipse(borderRadius: topR.clamp(0.0, 999.0))
        : LiquidVerticalRoundedSuperellipse(
            topRadius: topR.clamp(0.0, 999.0),
            bottomRadius: bottomR.clamp(0.0, 999.0),
          );

    return RepaintBoundary(
      child: AdaptiveGlass(
        shape: shape,
        quality: isUltra ? GlassQuality.premium : GlassQuality.standard,
        settings: resolveSettings(
          level: level,
          tint: tint,
          baseColor: base,
          isDark: isDark,
          blurSigma: blurSigma,
          opacity: opacity,
        ),
        child: RepaintBoundary(child: child),
      ),
    );
  }

  /// Maps [level] (`standard` / `ultra`) and continuous [tint] (`0.0` clear
  /// glass .. `1.0` frosted tinted glass) to bounded optical parameters.
  static LiquidGlassSettings resolveSettings({
    required LiquidGlassLevel level,
    required double tint,
    required Color baseColor,
    required bool isDark,
    double blurSigma = 24.0,
    double opacity = 0.62,
  }) {
    final isUltra = level == LiquidGlassLevel.ultra;
    final t = tint.clamp(0.0, 1.0);
    final opacityScale = (opacity / 0.62).clamp(0.75, 1.18);
    final baseAlpha = isDark
        ? ui.lerpDouble(isUltra ? 0.12 : 0.16, 0.78, t)!
        : ui.lerpDouble(isUltra ? 0.14 : 0.18, 0.84, t)!;
    final glassAlpha =
        (baseAlpha * ui.lerpDouble(opacityScale, 1.0, t)!).clamp(0.10, 0.88);
    final blurFactor = isUltra
        ? ui.lerpDouble(0.24, 0.68, t)!
        : ui.lerpDouble(0.20, 0.56, t)!;
    final effectiveBlur = (blurSigma * blurFactor).clamp(3.0, 20.0);
    final effectiveLight = isUltra
        ? ui.lerpDouble(0.88, 0.50, t)!
        : ui.lerpDouble(0.62, 0.34, t)!;
    final effectiveRefraction = isUltra
        ? ui.lerpDouble(1.38, 1.20, t)!
        : ui.lerpDouble(1.22, 1.12, t)!;
    final effectiveThickness = isUltra
        ? ui.lerpDouble(28.0, 20.0, t)!
        : ui.lerpDouble(18.0, 14.0, t)!;
    final effectiveAberration = isUltra
        ? ui.lerpDouble(0.038, 0.016, t)!
        : ui.lerpDouble(0.014, 0.006, t)!;
    final effectiveSaturation = isUltra
        ? ui.lerpDouble(1.62, 1.28, t)!
        : ui.lerpDouble(1.42, 1.18, t)!;

    return LiquidGlassSettings(
      blur: effectiveBlur,
      thickness: effectiveThickness,
      refractiveIndex: effectiveRefraction,
      chromaticAberration: effectiveAberration,
      lightIntensity: effectiveLight,
      saturation: effectiveSaturation,
      glassColor: baseColor.withValues(alpha: glassAlpha),
    );
  }
}

/// Circular floating liquid-glass icon button (unified across subpages,
/// desktop top bar, mobile header, and carousel controls).
class Md3eGlassIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;
  final Color? iconColor;

  const Md3eGlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 38,
    this.iconSize = 19,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final btn = MotionPressScale(
      enabled: onPressed != null,
      pressedScale: 0.91,
      scene: MotionScene.liquidGlass,
      child: Md3eLiquidGlass(
        borderRadius: BorderRadius.circular(999),
        blurSigma: 20,
        opacity: 0.72,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(
                icon,
                size: iconSize,
                color: onPressed == null
                    ? cs.onSurface.withAlpha(90)
                    : (iconColor ?? cs.onSurface),
              ),
            ),
          ),
        ),
      ),
    );
    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

/// Circular floating liquid-glass back button for subpages (FlClash-inspired).
class Md3eFloatingBackButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final String tooltip;

  const Md3eFloatingBackButton({
    super.key,
    this.onPressed,
    this.tooltip = '返回',
  });

  @override
  Widget build(BuildContext context) {
    return Md3eGlassIconButton(
      icon: Icons.arrow_back_rounded,
      tooltip: tooltip,
      size: 42,
      iconSize: 20,
      onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
    );
  }
}

/// Propagates the desktop shell chrome inset (left floating glass rail + top
/// window header) so regular pages stay cleanly clear of floating chrome while
/// immersive full-window routes (e.g. Apple Music play stage) animate across
/// 100% of the window without clipping at the sidebar boundary.
class Md3eDesktopShellInset extends InheritedWidget {
  final EdgeInsets inset;

  const Md3eDesktopShellInset({
    super.key,
    required this.inset,
    required super.child,
  });

  static EdgeInsets of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<Md3eDesktopShellInset>()
            ?.inset ??
        EdgeInsets.zero;
  }

  @override
  bool updateShouldNotify(covariant Md3eDesktopShellInset oldWidget) =>
      oldWidget.inset != inset;
}

/// Floating vertical liquid-glass navigation capsule for desktop windows,
/// featuring a [MotionController]-driven pill indicator that inherits live
/// velocity across rapid tab switches and subtly morphs in Fluid mode.
class Md3eDesktopGlassRail extends StatefulWidget {
  final List<Md3eToolbarItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const Md3eDesktopGlassRail({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  @override
  State<Md3eDesktopGlassRail> createState() => _Md3eDesktopGlassRailState();
}

class _Md3eDesktopGlassRailState extends State<Md3eDesktopGlassRail>
    with SingleTickerProviderStateMixin {
  late final MotionController _indicatorCtrl = MotionController.unbounded(
    vsync: this,
    value: _clampedIndex(widget.selectedIndex).toDouble(),
    initialScene: MotionScene.navSwitch,
    debugLabel: 'DesktopGlassRailIndicator',
  );

  int _clampedIndex(int idx) =>
      widget.items.isEmpty ? 0 : idx.clamp(0, widget.items.length - 1);

  @override
  void didUpdateWidget(covariant Md3eDesktopGlassRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _clampedIndex(widget.selectedIndex);
    final prev = _clampedIndex(oldWidget.selectedIndex);
    if (next != prev) {
      final motion = MotionTheme.maybeOf(context);
      _indicatorCtrl.animateTo(
        next.toDouble(),
        scene: MotionScene.navSwitch,
        theme: motion,
      );
    }
  }

  @override
  void dispose() {
    _indicatorCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final motion = MotionTheme.of(context);
    final safeIndex = _clampedIndex(widget.selectedIndex);
    const slotHeight = 62.0;
    const pad = 6.0;

    return Align(
      alignment: Alignment.topCenter,
      child: Md3eLiquidGlass(
        borderRadius: BorderRadius.circular(28),
        blurSigma: 24,
        opacity: 0.72,
        child: Material(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.all(pad),
            child: SizedBox(
              width: 60,
              height: slotHeight * widget.items.length,
              child: Stack(
                children: [
                  AnimatedBuilder(
                    animation: _indicatorCtrl.animation,
                    builder: (context, child) {
                      final pos = _indicatorCtrl.value.clamp(
                        0.0,
                        math.max(0.0, (widget.items.length - 1).toDouble()),
                      );
                      final vel = _indicatorCtrl.velocity.abs();
                      final stretchY = motion.isFluid && !motion.isReduced
                          ? (1.0 + vel * 0.015).clamp(1.0, 1.14)
                          : 1.0;
                      final squeezeX = motion.isFluid && !motion.isReduced
                          ? (1.0 - vel * 0.007).clamp(0.93, 1.0)
                          : 1.0;
                      return Positioned(
                        top: slotHeight * pos,
                        left: 0,
                        right: 0,
                        height: slotHeight,
                        child: Transform.scale(
                          scaleX: squeezeX,
                          scaleY: stretchY,
                          child: child,
                        ),
                      );
                    },
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: cs.primaryContainer.withAlpha(isDark ? 195 : 220),
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(widget.items.length, (i) {
                      final item = widget.items[i];
                      final selected = i == safeIndex;
                      final fg = selected
                          ? cs.onPrimaryContainer
                          : cs.onSurfaceVariant;
                      return SizedBox(
                        height: slotHeight,
                        width: 60,
                        child: Tooltip(
                          message: item.label,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(22),
                            onTap: () => widget.onSelected(i),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Badge(
                                  isLabelVisible: item.showBadge,
                                  backgroundColor: cs.safePrimaryFill,
                                  child: Icon(
                                    selected ? item.selectedIcon : item.icon,
                                    size: 21,
                                    color: fg,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: selected
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: fg,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Presents a physics-driven liquid-glass modal bottom sheet backed by
/// [showMotionSnapSheet], featuring smooth Squircle top corners, spring
/// entrance/release, optional multi-stop [detents], and seamless inner
/// `ScrollController` handoff.
Future<T?> showMd3eGlassBottomSheet<T>({
  required BuildContext context,
  WidgetBuilder? builder,
  MotionSnapSheetBuilder? scrollBuilder,
  bool isScrollControlled = true,
  bool showDragHandle = true,
  List<double>? detents,
  double? initialExtent,
  double maxWidth = 640.0,
  bool enableDrag = true,
}) {
  assert(
    builder != null || scrollBuilder != null,
    'Provide either builder or scrollBuilder to showMd3eGlassBottomSheet.',
  );
  final hasDetents = detents != null && detents.isNotEmpty;
  return showMotionSnapSheet<T>(
    context: context,
    detents: detents,
    initialExtent: initialExtent,
    maxHeightFraction: isScrollControlled ? 0.92 : 0.65,
    maxWidth: maxWidth,
    barrierColor: Colors.black.withAlpha(92),
    enableDrag: enableDrag,
    chromeBuilder: (ctx, content) {
      final cs = Theme.of(ctx).colorScheme;
      return Md3eLiquidGlass(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        blurSigma: 28,
        opacity: 0.68,
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: hasDetents ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showDragHandle)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 6),
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: cs.onSurfaceVariant.withAlpha(115),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ),
              if (hasDetents)
                Expanded(child: content)
              else
                Flexible(child: content),
            ],
          ),
        ),
      );
    },
    builder: (ctx, scrollController) {
      if (scrollBuilder != null) {
        return scrollBuilder(ctx, scrollController);
      }
      return builder!(ctx);
    },
  );
}

/// Entry for [showMd3eGlassMenu].
sealed class Md3eMenuEntry<T> {
  const Md3eMenuEntry();
}

/// Selectable action row inside [showMd3eGlassMenu].
class Md3eMenuItem<T> extends Md3eMenuEntry<T> {
  final T value;
  final IconData? icon;
  final Widget? leading;
  final String label;
  final String? subtitle;
  final bool selected;
  final Color? iconColor;
  final Color? textColor;

  const Md3eMenuItem({
    required this.value,
    this.icon,
    this.leading,
    required this.label,
    this.subtitle,
    this.selected = false,
    this.iconColor,
    this.textColor,
  });
}

/// Subtle horizontal divider inside [showMd3eGlassMenu].
class Md3eMenuDivider<T> extends Md3eMenuEntry<T> {
  const Md3eMenuDivider();
}

/// Displays a liquid-glass MD3E context menu anchored near [globalPosition].
/// Automatically flips upward/leftward and clamps inside the viewport so items
/// are never clipped or obscured by window edges or bottom bars.
Future<T?> showMd3eGlassMenu<T>({
  required BuildContext context,
  required Offset globalPosition,
  required List<Md3eMenuEntry<T>> items,
  double edgeMargin = 14,
}) {
  final motion = MotionTheme.maybeOf(context);
  final capturedThemes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context, rootNavigator: true).context,
  );
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭菜单',
    barrierColor: Colors.transparent,
    transitionDuration: motion.dialogTransition,
    pageBuilder: (dialogCtx, animation, secondaryAnimation) =>
        capturedThemes.wrap(
      Builder(
        builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      final size = MediaQuery.sizeOf(ctx);
      final openLeft = globalPosition.dx > size.width * 0.65;
      final openUp = globalPosition.dy > size.height * 0.55;
      final scaleOrigin = Alignment(
        openLeft ? 0.85 : -0.85,
        openUp ? 0.85 : -0.85,
      );

      final menuBody = Md3eLiquidGlass(
        borderRadius: BorderRadius.circular(20),
        blurSigma: 24,
        opacity: 0.72,
        child: Material(
          color: Colors.transparent,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
            child: IntrinsicWidth(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final entry in items)
                    switch (entry) {
                      Md3eMenuDivider<T>() => Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: Divider(
                          height: 1,
                          thickness: 0.8,
                          color: cs.outlineVariant.withAlpha(85),
                        ),
                      ),
                      Md3eMenuItem<T>() => Container(
                        decoration: entry.selected
                            ? ShapeDecoration(
                                color: cs.primaryContainer.withAlpha(
                                  Theme.of(ctx).brightness == Brightness.dark
                                      ? 95
                                      : 135,
                                ),
                                shape: squircleShape(13),
                              )
                            : null,
                        child: InkWell(
                          customBorder: squircleShape(13),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            Navigator.of(ctx).pop(entry.value);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (entry.leading != null)
                                  entry.leading!
                                else if (entry.icon != null)
                                  Icon(
                                    entry.icon,
                                    size: 18,
                                    color:
                                        entry.iconColor ?? cs.onSurfaceVariant,
                                  ),
                                if (entry.leading != null || entry.icon != null)
                                  const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        entry.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: entry.selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color:
                                              entry.textColor ??
                                              (entry.selected
                                                  ? cs.accentInk
                                                  : cs.onSurface),
                                        ),
                                      ),
                                      if (entry.subtitle != null)
                                        Text(
                                          entry.subtitle!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (entry.selected) ...[
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.check_rounded,
                                    size: 17,
                                    color: cs.accentInk,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    },
                ],
              ),
            ),
          ),
        ),
      );

      final dialogSpring = motion.spring(MotionScene.dialog);
      return SafeArea(
        child: CustomSingleChildLayout(
          delegate: _Md3eGlassMenuLayoutDelegate(
            anchor: globalPosition,
            edgeMargin: edgeMargin,
          ),
          child: motion.isReduced
              ? menuBody
              : AnimatedBuilder(
                  animation: animation,
                  builder: (_, child) {
                    final t = animation.value.clamp(0.0, 1.0);
                    final fade = MotionCurves.effectsFast.transform(t);
                    final spatialCurve =
                        animation.status == AnimationStatus.reverse
                        ? MotionCurves.effectsFast
                        : dialogSpring;
                    final scale = (motion.isFluid ? 0.90 : 0.93) +
                        (motion.isFluid ? 0.10 : 0.07) *
                            spatialCurve.transform(t);
                    return Opacity(
                      opacity: fade.clamp(0.0, 1.0),
                      child: Transform.scale(
                        scale: scale.clamp(0.85, 1.08),
                        alignment: scaleOrigin,
                        child: child,
                      ),
                    );
                  },
                  child: menuBody,
                ),
        ),
      );
        },
      ),
    ),
  );
}

class _Md3eGlassMenuLayoutDelegate extends SingleChildLayoutDelegate {
  final Offset anchor;
  final double edgeMargin;

  _Md3eGlassMenuLayoutDelegate({
    required this.anchor,
    required this.edgeMargin,
  });

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final availW = math.max(160.0, constraints.maxWidth - edgeMargin * 2);
    final availH = math.max(120.0, constraints.maxHeight - edgeMargin * 2);
    return BoxConstraints(
      minWidth: math.min(204.0, availW),
      maxWidth: math.min(272.0, availW),
      maxHeight: availH,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const gap = 4.0;
    double x = anchor.dx + gap;
    if (x + childSize.width > size.width - edgeMargin) {
      x = anchor.dx - childSize.width - gap;
    }
    final maxX = math.max(edgeMargin, size.width - childSize.width - edgeMargin);
    x = x.clamp(edgeMargin, maxX);

    double y = anchor.dy + gap;
    if (y + childSize.height > size.height - edgeMargin) {
      y = anchor.dy - childSize.height - gap;
    }
    final maxY = math.max(edgeMargin, size.height - childSize.height - edgeMargin);
    y = y.clamp(edgeMargin, maxY);

    return Offset(x, y);
  }

  @override
  bool shouldRelayout(covariant _Md3eGlassMenuLayoutDelegate oldDelegate) =>
      oldDelegate.anchor != anchor || oldDelegate.edgeMargin != edgeMargin;
}

VoidCallback? _dismissActiveMd3eToast;

/// Displays a sleek, non-blocking liquid-glass toast pill at the top of the
/// screen so it never blocks the floating player bar or mobile navigation dock.
///
/// Wrapped inside [MaterialType.transparency] with explicit
/// `TextDecoration.none` so overlay text never shows Flutter's yellow debug
/// underlines.
void showMd3eGlassToast(
  BuildContext context,
  String message, {
  IconData icon = Icons.check_circle_rounded,
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration = const Duration(seconds: 2),
}) {
  if (!context.mounted) return;
  final scope = context.getInheritedWidgetOfExactType<Md3eGlassScope>();
  final level = scope?.level ?? LiquidGlassLevel.standard;
  final tint = scope?.tint ?? 0.45;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);

  if (overlay != null) {
    _dismissActiveMd3eToast?.call();
    final capturedThemes = InheritedTheme.capture(
      from: context,
      to: overlay.context,
    );
    late final OverlayEntry entry;
    var removed = false;
    void removeNow() {
      if (removed) return;
      removed = true;
      if (identical(_dismissActiveMd3eToast, removeNow)) {
        _dismissActiveMd3eToast = null;
      }
      entry.remove();
      entry.dispose();
    }

    _dismissActiveMd3eToast = removeNow;
    entry = OverlayEntry(
      builder: (_) => capturedThemes.wrap(
        Md3eGlassScope(
          level: level,
          tint: tint,
          child: _Md3eTopGlassToast(
            message: message,
            icon: icon,
            actionLabel: actionLabel,
            onAction: onAction,
            duration: duration,
            onDismissed: removeNow,
          ),
        ),
      ),
    );
    overlay.insert(entry);
    return;
  }

  final cs = Theme.of(context).colorScheme;
  final width = MediaQuery.sizeOf(context).width;
  final bottomMargin = width >= 820 ? 104.0 : 150.0;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: duration,
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.transparent,
        elevation: 0,
        padding: EdgeInsets.zero,
        margin: EdgeInsets.fromLTRB(16, 0, 16, bottomMargin),
        content: Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Md3eLiquidGlass(
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  14,
                  9,
                  actionLabel != null ? 8 : 16,
                  9,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 17, color: cs.safePrimaryFill),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    if (actionLabel != null && onAction != null) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: cs.safePrimaryFill,
                        ),
                        onPressed: () {
                          messenger.hideCurrentSnackBar();
                          onAction();
                        },
                        child: Text(
                          actionLabel,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
}

class _Md3eTopGlassToast extends StatefulWidget {
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;
  final VoidCallback onDismissed;

  const _Md3eTopGlassToast({
    required this.message,
    required this.icon,
    required this.duration,
    required this.onDismissed,
    this.actionLabel,
    this.onAction,
  });

  @override
  State<_Md3eTopGlassToast> createState() => _Md3eTopGlassToastState();
}

class _Md3eTopGlassToastState extends State<_Md3eTopGlassToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    reverseDuration: const Duration(milliseconds: 190),
  );
  late final CurvedAnimation _fade = CurvedAnimation(
    parent: _ctrl,
    curve: MotionCurves.effects,
    reverseCurve: MotionCurves.effectsFast,
  );
  late final CurvedAnimation _slideCurve = CurvedAnimation(
    parent: _ctrl,
    curve: MotionCurves.listEntrance,
    reverseCurve: MotionCurves.effectsFast,
  );
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, -0.35),
    end: Offset.zero,
  ).animate(_slideCurve);
  Timer? _timer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, _dismiss);
  }

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MotionTheme.of(context).isReduced;
    _ctrl.duration = reduced ? Duration.zero : const Duration(milliseconds: 280);
    _ctrl.reverseDuration =
        reduced ? Duration.zero : const Duration(milliseconds: 190);
    if (!_started) {
      _started = true;
      _ctrl.forward();
    }
  }

  Future<void> _dismiss() async {
    if (_closing) return;
    _closing = true;
    _timer?.cancel();
    if (mounted) {
      await _ctrl.reverse();
    }
    widget.onDismissed();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _fade.dispose();
    _slideCurve.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final reduced = MotionTheme.of(context).isReduced;
    final fade = _fade;
    final slide = reduced
        ? const AlwaysStoppedAnimation<Offset>(Offset.zero)
        : _slide;

    final pill = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Md3eLiquidGlass(
        borderRadius: BorderRadius.circular(28),
        blurSigma: 22,
        opacity: 0.72,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              11,
              widget.actionLabel != null ? 10 : 18,
              11,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 18, color: cs.safePrimaryFill),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    widget.message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
                if (widget.actionLabel != null && widget.onAction != null) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: cs.safePrimaryFill,
                    ),
                    onPressed: () {
                      _dismiss();
                      widget.onAction!();
                    },
                    child: Text(
                      widget.actionLabel!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.none,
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

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Align(
            alignment: Alignment.topCenter,
            child: FadeTransition(
              opacity: fade,
              child: SlideTransition(
                position: slide,
                child: Dismissible(
                  key: const ValueKey('md3e-top-glass-toast'),
                  direction: DismissDirection.up,
                  onDismissed: (_) {
                    _closing = true;
                    _timer?.cancel();
                    widget.onDismissed();
                  },
                  child: pill,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// FlClash-inspired MD3E Bottom Navigation Bar:
/// - `BottomBarStyle.floating`: frosted liquid-glass floating capsule with a
///   spring-gliding pill indicator behind the selected destination.
/// - `BottomBarStyle.fixed`: classic docked bottom navigation bar with MD3
///   pill icon indicators.
class Md3eFloatingToolbar extends StatelessWidget {
  final List<Md3eToolbarItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final BottomBarStyle style;
  final Widget? bottomAccessory;

  const Md3eFloatingToolbar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.style = BottomBarStyle.floating,
    this.bottomAccessory,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final glassLevel = Md3eGlassScope.levelOf(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = reduced ? Duration.zero : Md3eMotion.spatialFastDuration;
    final narrow = MediaQuery.sizeOf(context).width < 340;
    final safeIndex = items.isEmpty
        ? 0
        : selectedIndex.clamp(0, items.length - 1);

    if (style == BottomBarStyle.fixed) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (bottomAccessory != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: bottomAccessory!,
            ),
          Material(
            color: cs.surfaceContainer,
            surfaceTintColor: Colors.transparent,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: cs.outlineVariant.withAlpha(80)),
                ),
              ),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  height: narrow ? 58 : 68,
                  child: Row(
                    children: List.generate(items.length, (i) {
                      final item = items[i];
                      final selected = i == safeIndex;
                      return Expanded(
                        child: Tooltip(
                          message: item.label,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              if (!selected) HapticFeedback.selectionClick();
                              onSelected(i);
                            },
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AnimatedContainer(
                                  duration: duration,
                                  curve: Md3eMotion.spatialFast,
                                  width: selected ? 58 : 36,
                                  height: 30,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? cs.primaryContainer
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Badge(
                                    isLabelVisible: item.showBadge,
                                    backgroundColor: cs.safePrimaryFill,
                                    child: Icon(
                                      selected ? item.selectedIcon : item.icon,
                                      size: 21,
                                      color: selected
                                          ? cs.onPrimaryContainer
                                          : cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                if (!narrow) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: selected
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: selected
                                          ? cs.onSurface
                                          : cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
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
        ],
      );
    }

    // Use real GPU-refracting GlassTabBar.bottom from liquid_glass_widgets
    // when Liquid Glass is active (standard / ultra), with native jelly
    // droplet lens, LensContentWarp, and seamless bottomAccessory mini-player.
    if (glassLevel != LiquidGlassLevel.off && items.isNotEmpty) {
      final isUltra = glassLevel == LiquidGlassLevel.ultra;
      final glassTint = Md3eGlassScope.tintOf(context);
      final barGlassSettings = Md3eLiquidGlass.resolveSettings(
        level: glassLevel,
        tint: glassTint,
        baseColor: isDark ? cs.surfaceContainerHigh : cs.surface,
        isDark: isDark,
        blurSigma: 24.0,
        opacity: 0.62,
      );
      return RepaintBoundary(
        child: Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: GlassTabBar.bottom(
              selectedIndex: safeIndex,
              onTabSelected: onSelected,
              quality: isUltra ? GlassQuality.premium : GlassQuality.standard,
              settings: barGlassSettings,
              barHeight: narrow ? 52 : 60,
              horizontalPadding: 14,
              verticalPadding: 10,
              bottomAccessory: bottomAccessory == null
                  ? null
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: RepaintBoundary(child: bottomAccessory),
                    ),
              bottomAccessoryEnabled: bottomAccessory != null,
              bottomAccessorySpacing: 8,
              indicatorColor: cs.primaryContainer.withAlpha(isDark ? 155 : 190),
              selectedIconColor: cs.onPrimaryContainer,
              selectedLabelColor: cs.onPrimaryContainer,
              unselectedIconColor: cs.onSurfaceVariant,
              unselectedLabelColor: cs.onSurfaceVariant,
              iconSize: 21,
              labelFontSize: 11,
              tabs: [
                for (final item in items)
                  GlassTab(
                    icon: Badge(
                      isLabelVisible: item.showBadge,
                      backgroundColor: cs.safePrimaryFill,
                      child: Icon(item.icon, size: 21),
                    ),
                    activeIcon: Badge(
                      isLabelVisible: item.showBadge,
                      backgroundColor: cs.safePrimaryFill,
                      child: Icon(item.selectedIcon, size: 21),
                    ),
                    label: narrow ? null : item.label,
                    semanticLabel: item.label,
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (bottomAccessory != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
            child: Center(
              heightFactor: 1.0,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: bottomAccessory!,
              ),
            ),
          ),
        _FloatingGlassDock(
          items: items,
          selectedIndex: safeIndex,
          onSelected: onSelected,
          narrow: narrow,
          reduced: reduced,
        ),
      ],
    );
  }
}

class _FloatingGlassDock extends StatefulWidget {
  final List<Md3eToolbarItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool narrow;
  final bool reduced;

  const _FloatingGlassDock({
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    required this.narrow,
    required this.reduced,
  });

  @override
  State<_FloatingGlassDock> createState() => _FloatingGlassDockState();
}

class _FloatingGlassDockState extends State<_FloatingGlassDock>
    with TickerProviderStateMixin {
  late final MotionController _posCtrl;
  late final AnimationController _liftCtrl;
  bool _dragging = false;
  double _dragVelocity = 0.0;
  int _lastHapticIndex = -1;

  @override
  void initState() {
    super.initState();
    _posCtrl = MotionController.unbounded(
      vsync: this,
      value: widget.selectedIndex.toDouble(),
      initialScene: MotionScene.navSwitch,
      debugLabel: 'FloatingGlassDockPos',
    );
    _liftCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 280),
    );
    _lastHapticIndex = widget.selectedIndex;
  }

  @override
  void didUpdateWidget(covariant _FloatingGlassDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging && oldWidget.selectedIndex != widget.selectedIndex) {
      _animateToIndex(widget.selectedIndex, pulseLens: true);
    }
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    _liftCtrl.dispose();
    super.dispose();
  }

  void _animateToIndex(
    int target, {
    double velocity = 0.0,
    bool pulseLens = false,
  }) {
    final targetVal = target.toDouble();
    final motion = MotionTheme.maybeOf(context);
    if (widget.reduced || motion.isReduced) {
      _posCtrl.jumpTo(targetVal);
      _liftCtrl.value = 0.0;
      return;
    }
    _posCtrl.animateTo(
      targetVal,
      scene: MotionScene.navSwitch,
      theme: motion,
      velocityOverride: velocity != 0.0 ? velocity : null,
    );

    if (pulseLens && motion.isFluid) {
      _liftCtrl.forward().then((_) {
        Future<void>.delayed(const Duration(milliseconds: 90), () {
          if (mounted && !_dragging) {
            _liftCtrl.reverse();
          }
        });
      });
    } else {
      _liftCtrl.reverse();
    }
  }

  int _indexForX(double localX, double trackWidth) {
    final count = widget.items.length;
    if (count <= 1 || trackWidth <= 0) return 0;
    final slot = trackWidth / count;
    return (localX / slot).floor().clamp(0, count - 1);
  }

  double _continuousPosForX(double localX, double trackWidth) {
    final count = widget.items.length;
    if (count <= 1 || trackWidth <= 0) return 0.0;
    final slot = trackWidth / count;
    final raw = (localX - slot * 0.5) / slot;
    // Gentle rubber-band overscroll at the two ends of the capsule.
    if (raw < 0) return (raw * 0.28).clamp(-0.14, 0.0);
    final maxIdx = (count - 1).toDouble();
    if (raw > maxIdx) {
      return (maxIdx + (raw - maxIdx) * 0.28).clamp(maxIdx, maxIdx + 0.14);
    }
    return raw;
  }

  void _handleDragStart(DragStartDetails details, double trackWidth) {
    final screenW = MediaQuery.sizeOf(context).width;
    final sysGestures = MediaQuery.systemGestureInsetsOf(context);
    final leftGuard = math.max(sysGestures.left, 16.0);
    final rightGuard = math.max(sysGestures.right, 16.0);
    final gx = details.globalPosition.dx;
    if (gx <= leftGuard || gx >= screenW - rightGuard) {
      return;
    }
    _dragging = true;
    _dragVelocity = 0.0;
    _posCtrl.stop();
    if (!widget.reduced) {
      _liftCtrl.forward();
    }
    final nextPos = _continuousPosForX(details.localPosition.dx, trackWidth);
    _posCtrl.value = nextPos;
    final nearest = nextPos.round().clamp(0, widget.items.length - 1);
    _lastHapticIndex = nearest;
  }

  void _handleDragUpdate(DragUpdateDetails details, double trackWidth) {
    if (!_dragging) return;
    final slot = trackWidth / math.max(1, widget.items.length);
    final nextPos = _continuousPosForX(details.localPosition.dx, trackWidth);
    _posCtrl.value = nextPos;
    _dragVelocity = (_dragVelocity * 0.65) + ((details.delta.dx / slot) * 0.35);
    final nearest = nextPos.round().clamp(0, widget.items.length - 1);
    if (nearest != _lastHapticIndex) {
      _lastHapticIndex = nearest;
      HapticFeedback.selectionClick();
    }
  }

  void _handleDragEnd(DragEndDetails details, double trackWidth) {
    if (!_dragging) return;
    _dragging = false;
    final slot = trackWidth / math.max(1, widget.items.length);
    final velSlots = details.velocity.pixelsPerSecond.dx / math.max(1.0, slot);
    // Project slightly along flick velocity so quick swipes land naturally.
    final projected = _posCtrl.value + (velSlots * 0.055).clamp(-0.6, 0.6);
    final target = projected.round().clamp(0, widget.items.length - 1);
    _dragVelocity = 0.0;
    _animateToIndex(target, velocity: velSlots.clamp(-14.0, 14.0));
    if (target != widget.selectedIndex) {
      widget.onSelected(target);
    }
  }

  void _handleDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _dragVelocity = 0.0;
    _animateToIndex(widget.selectedIndex);
  }

  void _handleTapSlot(int idx) {
    if (idx == widget.selectedIndex) {
      // Subtle tactile lens pulse even when re-tapping active tab.
      if (!widget.reduced) {
        _liftCtrl.forward().then((_) {
          if (mounted && !_dragging) _liftCtrl.reverse();
        });
      }
      return;
    }
    HapticFeedback.selectionClick();
    _animateToIndex(idx, pulseLens: true);
    widget.onSelected(idx);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final glassLevel = Md3eGlassScope.levelOf(context);
    final barHeight = widget.narrow ? 46.0 : 56.0;
    final count = math.max(1, widget.items.length);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
        child: Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final trackWidth = math.max(1.0, constraints.maxWidth - 10);
                final slotWidth = trackWidth / count;

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (d) =>
                      _handleDragStart(d, trackWidth),
                  onHorizontalDragUpdate: (d) =>
                      _handleDragUpdate(d, trackWidth),
                  onHorizontalDragEnd: (d) => _handleDragEnd(d, trackWidth),
                  onHorizontalDragCancel: _handleDragCancel,
                  onTapUp: (d) =>
                      _handleTapSlot(_indexForX(d.localPosition.dx - 5, trackWidth)),
                  child: AnimatedBuilder(
                    animation: Listenable.merge([
                      _posCtrl.animation,
                      _liftCtrl,
                    ]),
                    builder: (context, _) {
                      final pos = _posCtrl.value;
                      final lift = Curves.easeOutBack
                          .transform(_liftCtrl.value.clamp(0.0, 1.0))
                          .clamp(0.0, 1.15);
                      final liftClamped = _liftCtrl.value.clamp(0.0, 1.0);
                      // Combine live drag velocity and spring flight velocity so
                      // both dragging and tapping produce juicy liquid stretch.
                      final rawVel = _dragging
                          ? (_dragVelocity * 2.6)
                          : (_posCtrl.velocity * 0.085);
                      final clampedVel = rawVel.clamp(-1.0, 1.0);
                      final speed = clampedVel.abs();

                      final lensScaleX =
                          1.0 + 0.14 * lift + 0.30 * speed;
                      final lensScaleY =
                          1.0 + 0.24 * lift - 0.16 * speed;
                      final skewX = (-clampedVel * 0.10).clamp(-0.11, 0.11);
                      final pillLeft = 5.0 + pos * slotWidth;

                      final restingFill = cs.primaryContainer.withAlpha(232);
                      final liftedFill = Color.alphaBlend(
                        Colors.white.withValues(
                          alpha: isDark ? 0.14 : 0.48,
                        ),
                        cs.primaryContainer.withValues(
                          alpha: isDark ? 0.28 : 0.22,
                        ),
                      );
                      final pillFill = Color.lerp(
                        restingFill,
                        liftedFill,
                        liftClamped,
                      )!;

                      final lensMatrix = Matrix4.identity()
                        ..setEntry(0, 1, skewX)
                        ..scaleByDouble(lensScaleX, lensScaleY, 1.0, 1.0);

                      final lensWidget = Transform(
                        alignment: Alignment.center,
                        transform: lensMatrix,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: liftClamped > 0.02
                                ? [
                                    BoxShadow(
                                      color: cs.shadow.withValues(
                                        alpha: (isDark ? 0.48 : 0.22) *
                                            liftClamped,
                                      ),
                                      blurRadius: 22 * liftClamped,
                                      spreadRadius: -1,
                                      offset: Offset(
                                        -clampedVel * 4,
                                        7 * liftClamped,
                                      ),
                                    ),
                                  ]
                                : const [],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: (liftClamped > 0.04 &&
                                    glassLevel != LiquidGlassLevel.off)
                                ? BackdropFilter(
                                    filter: ui.ImageFilter.blur(
                                      sigmaX: 12 * liftClamped,
                                      sigmaY: 12 * liftClamped,
                                    ),
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        gradient: LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          stops: const [0.0, 0.35, 0.72, 1.0],
                                          colors: [
                                            Color.alphaBlend(
                                              Colors.white.withValues(
                                                alpha: (isDark ? 0.34 : 0.85) *
                                                    liftClamped,
                                              ),
                                              pillFill,
                                            ),
                                            pillFill,
                                            pillFill.withValues(
                                              alpha: (isDark ? 0.26 : 0.22),
                                            ),
                                            Color.alphaBlend(
                                              Colors.white.withValues(
                                                alpha: (isDark ? 0.22 : 0.65) *
                                                    liftClamped,
                                              ),
                                              pillFill,
                                            ),
                                          ],
                                        ),
                                        border: Border.all(
                                          color: Colors.white.withValues(
                                            alpha: (isDark ? 0.55 : 0.95) *
                                                liftClamped,
                                          ),
                                          width: 1.5 * liftClamped,
                                        ),
                                      ),
                                    ),
                                  )
                                : DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: pillFill,
                                      borderRadius: BorderRadius.circular(999),
                                      border: liftClamped > 0.02
                                          ? Border.all(
                                              color: Colors.white.withValues(
                                                alpha: (isDark ? 0.42 : 0.85) *
                                                    liftClamped,
                                              ),
                                              width: 1.4 * liftClamped,
                                            )
                                          : null,
                                    ),
                                  ),
                          ),
                        ),
                      );

                      return SizedBox(
                        height: barHeight + 10,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            // Base frosted glass capsule dock
                            Positioned.fill(
                              child: Md3eLiquidGlass(
                                borderRadius: BorderRadius.circular(999),
                                blurSigma: 22,
                                opacity: 0.72,
                                child: const SizedBox.expand(),
                              ),
                            ),
                            // Floating liquid-glass droplet lens (can bulge past rim)
                            Positioned(
                              left: pillLeft,
                              top: 5,
                              bottom: 5,
                              width: slotWidth,
                              child: IgnorePointer(child: lensWidget),
                            ),
                            // Tab destinations with continuous proximity color, lift & magnification
                            Positioned.fill(
                              child: Padding(
                                padding: const EdgeInsets.all(5),
                                child: Row(
                                  children: List.generate(
                                    widget.items.length,
                                    (i) {
                                      final item = widget.items[i];
                                      final proximity =
                                          (1.0 - (pos - i).abs()).clamp(
                                            0.0,
                                            1.0,
                                          );
                                      final active = proximity > 0.5;
                                      final fg = Color.lerp(
                                        cs.onSurfaceVariant,
                                        cs.onPrimaryContainer,
                                        proximity,
                                      )!;
                                      final itemScale =
                                          1.0 + 0.16 * proximity * liftClamped;
                                      final liftY =
                                          -2.5 * proximity * liftClamped;

                                      return Expanded(
                                        child: Tooltip(
                                          message: item.label,
                                          child: Center(
                                            child: Transform.translate(
                                              offset: Offset(0, liftY),
                                              child: Transform.scale(
                                                scale: itemScale,
                                                child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Badge(
                                                    isLabelVisible:
                                                        item.showBadge,
                                                    backgroundColor:
                                                        cs.safePrimaryFill,
                                                    child: Icon(
                                                      active
                                                          ? item.selectedIcon
                                                          : item.icon,
                                                      size: 21,
                                                      color: fg,
                                                    ),
                                                  ),
                                                  if (!widget.narrow) ...[
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      item.label,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight: active
                                                            ? FontWeight.w800
                                                            : FontWeight.w600,
                                                        color: fg,
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                    },
                  ),
                );
              },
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

  late final ValueNotifier<double> _phase = ValueNotifier<double>(0.0);
  int _lastTickMs = 0;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onTick);
  }

  void _onTick() {
    // Cap wave repaint rate to ~30fps (33ms) — visually identical for a 1.4s
    // gentle wave, while cutting 120Hz mobile GPU/compositor wakes by 4x.
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastTickMs < 32) return;
    _lastTickMs = nowMs;
    _phase.value = _ctrl.value * 2 * math.pi;
  }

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
    _ctrl.removeListener(_onTick);
    _ctrl.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final activeColor = widget.color ?? cs.safePrimaryFill;
    final bgTrack = widget.trackColor ?? cs.onSurface.withAlpha(36);

    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: CustomPaint(
          isComplex: false,
          willChange: widget.animate,
          painter: _WavyProgressPainter(
            value: widget.value,
            phaseListenable: _phase,
            activeColor: activeColor,
            trackColor: bgTrack,
          ),
        ),
      ),
    );
  }
}

class _WavyProgressPainter extends CustomPainter {
  final double? value;
  final ValueListenable<double> phaseListenable;
  final Color activeColor;
  final Color trackColor;

  _WavyProgressPainter({
    required this.value,
    required this.phaseListenable,
    required this.activeColor,
    required this.trackColor,
  }) : super(repaint: phaseListenable);

  @override
  void paint(Canvas canvas, Size size) {
    final phase = phaseListenable.value;
    final cy = size.height / 2;
    final strokeWidth = (size.height * 0.36).clamp(2.4, 4.2);
    final amp = (size.height - strokeWidth) * 0.42;

    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = (strokeWidth * 0.85).clamp(2.0, 3.6)
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final startX = value == null
        ? ((phase / (2 * math.pi)) * size.width * 0.85) - size.width * 0.25
        : 0.0;
    final endX = value == null
        ? startX + size.width * 0.42
        : (value!.clamp(0.0, 1.0) * size.width);

    final clampedStart = startX.clamp(0.0, size.width);
    final clampedEnd = endX.clamp(0.0, size.width);

    if (value == null) {
      canvas.drawLine(Offset(0, cy), Offset(size.width, cy), trackPaint);
    } else if (clampedEnd < size.width - 2) {
      final trackStart = clampedEnd > 2 ? clampedEnd + 4.0 : 0.0;
      if (trackStart < size.width) {
        canvas.drawLine(
          Offset(trackStart, cy),
          Offset(size.width, cy),
          trackPaint,
        );
      }
    }

    if (clampedEnd - clampedStart < 2) return;

    final path = Path();
    const wavelength = 20.0;
    const step = 3.0;
    for (double x = clampedStart; x <= clampedEnd; x += step) {
      final y = cy + math.sin((x / wavelength) * 2 * math.pi - phase) * amp;
      if (x == clampedStart) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    // Ensure the wave terminates smoothly at the exact progress x.
    final endY = cy + math.sin((clampedEnd / wavelength) * 2 * math.pi - phase) * amp;
    path.lineTo(clampedEnd, endY);

    final activePaint = Paint()
      ..color = activeColor
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, activePaint);
  }

  @override
  bool shouldRepaint(covariant _WavyProgressPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.phaseListenable != phaseListenable ||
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
    final path = buildScallopedPolygonPath(
      Size.square(baseR * 2.2),
      lobes: 6,
      depth: 0.14 + 0.06 * wave,
      rotation: angleOffset,
    ).shift(center - Offset(baseR * 1.1, baseR * 1.1));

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
  final IconData? icon;
  final String? badge;
  final Widget? trailing;

  const Md3eSectionHeader({
    super.key,
    required this.title,
    this.icon,
    this.badge,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20, color: cs.primary),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: cs.onSurface,
                  ),
                ),
              ),
              if (badge != null && badge!.isNotEmpty) ...[
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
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
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing!,
        ],
      ],
    );
  }
}
