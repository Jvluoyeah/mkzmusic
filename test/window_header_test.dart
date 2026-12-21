import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/widgets/window_header.dart';
import 'package:window_manager/window_manager.dart';

void main() {
  testWidgets(
    'macOS keeps native controls clear in normal and mini windows',
    (tester) async {
      const key = Key('toolbar');
      Future<Rect> layout({bool mini = false, bool full = false}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: mini ? 360 : 860,
                height: mini ? 122 : 64,
                child: WindowHeader(
                  mini: mini,
                  enabled: !full,
                  child: const SizedBox.expand(key: key),
                ),
              ),
            ),
          ),
        );
        return tester.getRect(find.byKey(key));
      }

      expect((await layout()).left, greaterThanOrEqualTo(76));
      expect(find.byType(DragToMoveArea), findsOneWidget);
      expect(find.byType(WindowButtons), findsNothing);
      final mini = await layout(mini: true);
      expect(mini.top, greaterThanOrEqualTo(26));
      expect(mini.width, 360);
      expect(mini.height, greaterThanOrEqualTo(80));
      expect((await layout(full: true)).topLeft, Offset.zero);
      expect(find.byType(DragToMoveArea), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );
}
