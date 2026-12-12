import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/pages/setting/setting_page.dart';

void main() {
  testWidgets('preset cards align, reflow and keep their size on selection', (
    tester,
  ) async {
    var current = UiStylePreset.expressive;
    Future<void> render(double width, double scale) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: SingleChildScrollView(
                child: SizedBox(
                  width: width,
                  child: StylePresetPicker(
                    value: current,
                    onChanged: (v) => current = v,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    List<Rect> bounds() => [
      for (final preset in UiStylePreset.values)
        tester.getRect(
          find
              .ancestor(
                of: find.text(preset.label),
                matching: find.byType(InkWell),
              )
              .first,
        ),
    ];
    await render(620, 1);
    final before = bounds();
    expect(before.map((r) => r.bottom).toSet(), hasLength(1));
    expect(before.last.right, closeTo(620, 0.01));
    await tester.tap(find.text('紧凑桌面'));
    await render(620, 1);
    expect(current, UiStylePreset.compact);
    expect(bounds(), before);
    for (final width in [285.0, 620.0]) {
      await render(width, 2);
      final rects = bounds();
      expect(rects[1].top, greaterThan(rects.first.bottom));
      expect(rects.last.width, width);
    }
  });
}
