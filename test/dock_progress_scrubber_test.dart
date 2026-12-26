import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/widgets/dock_progress_scrubber.dart';

void main() {
  testWidgets('DockProgressScrubber opens local magnifier lens on drag and seeks on release', (tester) async {
    Duration? sought;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 40),
              child: SizedBox(
                width: 320,
                child: DockProgressScrubber(
                  position: const Duration(seconds: 30),
                  duration: const Duration(seconds: 200),
                  isPlaying: false,
                  color: Colors.teal,
                  trackColor: Colors.grey.shade300,
                  onSeek: (d) => sought = d,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final scrubber = find.byKey(const ValueKey('dock-progress-scrubber'));
    expect(scrubber, findsOneWidget);
    expect(find.byKey(const ValueKey('dock-progress-magnifier-lens')), findsNothing);

    final rect = tester.getRect(scrubber);
    final gesture = await tester.startGesture(
      Offset(rect.left + rect.width * 0.25, rect.center.dy),
    );
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();

    expect(find.byKey(const ValueKey('dock-progress-magnifier-lens')), findsOneWidget);

    // Drag further right and upward into fine-scrub precision mode.
    await gesture.moveBy(const Offset(60, -45));
    await tester.pump();
    expect(find.text('精细调节'), findsOneWidget);

    // Release commits seek and dismisses the floating magnification lens.
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('dock-progress-magnifier-lens')), findsNothing);
    expect(sought, isNotNull);
    expect(sought!.inSeconds, greaterThan(40));
  });

  testWidgets('DockProgressScrubber always dismisses magnifier on long-press cancel and release', (tester) async {
    Duration? sought;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 40),
              child: SizedBox(
                width: 320,
                child: DockProgressScrubber(
                  position: const Duration(seconds: 20),
                  duration: const Duration(seconds: 220),
                  isPlaying: false,
                  color: Colors.teal,
                  trackColor: Colors.grey.shade300,
                  onSeek: (d) => sought = d,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final scrubber = find.byKey(const ValueKey('dock-progress-scrubber'));
    final rect = tester.getRect(scrubber);

    // Case 1: Long-press accepted, then system cancels the pointer.
    final g1 = await tester.startGesture(
      Offset(rect.left + rect.width * 0.3, rect.center.dy),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('dock-progress-magnifier-lens')), findsOneWidget);

    await g1.cancel();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dock-progress-magnifier-lens')), findsNothing);
    expect(sought, isNull);

    // Case 2: Long-press accepted, moved, then released normally.
    final g2 = await tester.startGesture(
      Offset(rect.left + rect.width * 0.2, rect.center.dy),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('dock-progress-magnifier-lens')), findsOneWidget);
    await g2.moveBy(const Offset(80, 0));
    await tester.pump();
    await g2.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dock-progress-magnifier-lens')), findsNothing);
    expect(sought, isNotNull);
  });

  test('formatDockDuration formats minutes and hours cleanly', () {
    expect(formatDockDuration(const Duration(seconds: 5)), '00:05');
    expect(formatDockDuration(const Duration(minutes: 3, seconds: 42)), '03:42');
    expect(
      formatDockDuration(const Duration(hours: 1, minutes: 2, seconds: 9)),
      '1:02:09',
    );
  });
}
