import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mikazsukis_playlist/core/motion/motion.dart';

/// The first child is the cover, the second is the full lyrics page.
class CoverLyricsPager extends StatefulWidget {
  const CoverLyricsPager({
    super.key,
    required this.controller,
    required this.children,
  }) : assert(children.length == 2);

  final PageController controller;
  final List<Widget> children;

  @override
  State<CoverLyricsPager> createState() => _CoverLyricsPagerState();
}

class _CoverLyricsPagerState extends State<CoverLyricsPager> {
  int _lastPage = 0;

  @override
  void initState() {
    super.initState();
    _lastPage = widget.controller.initialPage;
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MotionTheme.of(context).isReduced;
    return PageView(
      controller: widget.controller,
      pageSnapping: false,
      physics: const CoverLyricsPhysics(),
      onPageChanged: (index) {
        if (index != _lastPage) {
          _lastPage = index;
          HapticFeedback.selectionClick();
        }
      },
      children: [
        for (var index = 0; index < widget.children.length; index++)
          if (reduceMotion)
            widget.children[index]
          else
            ListenableBuilder(
              listenable: widget.controller,
              child: widget.children[index],
              builder: (context, child) {
                // Use the actual position so reversing a drag never queues a fade.
                final page = widget.controller.hasClients
                    ? widget.controller.page
                    : null;
                final distance = page == null
                    ? 0.0
                    : (page - index).abs().clamp(0.0, 1.0);
                return Transform.scale(
                  scale: 1 - distance * (index == 0 ? 0.03 : 0.02),
                  child: Opacity(opacity: 1 - 0.2 * distance, child: child),
                );
              },
            ),
      ],
    );
  }
}

/// The cover and lyrics occupy the two ends of a full-width pager.
class CoverLyricsPhysics extends PageScrollPhysics {
  const CoverLyricsPhysics({super.parent});

  static const duration = Duration(milliseconds: 320);
  static const curve = Cubic(0.28, 0.74, 0.38, 1);

  @override
  CoverLyricsPhysics applyTo(ScrollPhysics? ancestor) =>
      CoverLyricsPhysics(parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.outOfRange || position.viewportDimension == 0) {
      return super.createBallisticSimulation(position, velocity);
    }
    final start = position.pixels;
    final min = position.minScrollExtent;
    final max = position.maxScrollExtent;
    final flingThreshold = toleranceFor(position).velocity.clamp(120.0, 260.0);
    final fling = velocity.abs() > flingThreshold;
    final forward = fling ? velocity > 0 : start >= (min + max) / 2;
    final target = forward ? max : min;
    if (start == target) return null;

    final pagesPerSecond = velocity.abs() / position.viewportDimension;
    final seconds =
        (duration.inMilliseconds - 60 * (pagesPerSecond / 4).clamp(0.0, 1.0)) /
        1000;
    return _CoverLyricsSlide(start, target, seconds);
  }
}

class _CoverLyricsSlide extends Simulation {
  _CoverLyricsSlide(this.start, this.target, this.seconds);

  final double start;
  final double target;
  final double seconds;

  @override
  double x(double time) {
    if (time <= 0) return start;
    if (isDone(time)) return target;
    return start +
        (target - start) * CoverLyricsPhysics.curve.transform(time / seconds);
  }

  @override
  double dx(double time) {
    if (isDone(time)) return 0;
    final step = tolerance.time;
    return (x(time + step) - x(time)) / step;
  }

  @override
  bool isDone(double time) => time >= seconds;
}
