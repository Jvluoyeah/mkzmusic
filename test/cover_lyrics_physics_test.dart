import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/pages/play/cover_lyrics_pager.dart';

void main() {
  const physics = CoverLyricsPhysics();
  FixedScrollMetrics metrics(double pixels) => FixedScrollMetrics(
    minScrollExtent: 0,
    maxScrollExtent: 400,
    pixels: pixels,
    viewportDimension: 400,
    axisDirection: AxisDirection.right,
    devicePixelRatio: 2,
  );

  test('release settles to nearest page within 340 ms without overshoot', () {
    for (final start in [160.0, 240.0]) {
      final target = start < 200 ? 0 : 400;
      final motion = physics.createBallisticSimulation(metrics(start), 0)!;
      expect((motion.x(0.12) - target).abs(), inInclusiveRange(32, 52));
      expect(motion.x(0.34), target);
      expect(motion.isDone(0.34), isTrue);
      expect(motion.dx(0.34), 0);
    }
  });

  test('a fast flick can reverse direction before the midpoint', () {
    final motion = physics.createBallisticSimulation(metrics(320), -1600)!;
    expect(motion.isDone(0.24), isFalse);
    expect(motion.x(0.28), 0);
    expect(motion.isDone(0.28), isTrue);
    expect(physics.createBallisticSimulation(metrics(0), 0), isNull);
  });

  testWidgets('scale and opacity follow page position in both directions', (
    tester,
  ) async {
    final controller = PageController();
    addTearDown(controller.dispose);
    const cover = SizedBox(key: ValueKey('cover'));
    const lyrics = SizedBox(key: ValueKey('lyrics'));
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: CoverLyricsPager(
          controller: controller,
          children: const [cover, lyrics],
        ),
      ),
    );

    void check(Widget child, double scale, double opacity) {
      final target = find.byWidget(child);
      final transform = tester.widget<Transform>(
        find.ancestor(of: target, matching: find.byType(Transform)).first,
      );
      final fade = tester.widget<Opacity>(
        find.ancestor(of: target, matching: find.byType(Opacity)).first,
      );
      expect(transform.transform.entry(0, 0), closeTo(scale, 0.0001));
      expect(fade.opacity, closeTo(opacity, 0.0001));
    }

    check(cover, 1, 1);
    for (final progress in [0.25, 0.5, 0.75, 0.5, 0.25]) {
      controller.jumpTo(controller.position.viewportDimension * progress);
      await tester.pump();
      check(cover, 1 - 0.03 * progress, 1 - 0.2 * progress);
      check(lyrics, 0.98 + 0.02 * progress, 0.8 + 0.2 * progress);
    }
    controller.jumpToPage(1);
    await tester.pump();
    check(lyrics, 1, 1);
  });

  testWidgets('drag stays under the finger and can interrupt settling', (
    tester,
  ) async {
    final controller = PageController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: CoverLyricsPager(
          controller: controller,
          children: const [SizedBox(), SizedBox()],
        ),
      ),
    );
    final drag = await tester.startGesture(const Offset(740, 300));
    await drag.moveBy(const Offset(-50, 0));
    final before = controller.offset;
    await drag.moveBy(const Offset(-450, 0));
    expect(controller.offset - before, closeTo(450, 0.1));
    await drag.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(controller.page, inExclusiveRange(0.70, 0.90));
    final reverse = await tester.startGesture(const Offset(50, 300));
    await reverse.moveBy(const Offset(50, 0));
    await reverse.moveBy(const Offset(550, 0));
    await reverse.up();
    await tester.pumpAndSettle();
    expect(controller.page, 0);
  });
}
