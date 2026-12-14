import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/widgets/color_picker.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';

void main() {
  test('theme hex', () {
    expect(parseColorCode('#aBc'), const Color(0xffaabbcc));
    expect(parseColorCode('0x102030'), const Color(0xff102030));
    expect(parseColorCode('orange'), isNull);
  });
  testWidgets('compact color picker applies code', (tester) async {
    tester.view.physicalSize = const Size(350, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Color? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await pickAppColor(context, Colors.red, theme: true);
              },
              child: const Text('pick'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('pick'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '#123456');
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(result, const Color(0xff123456));
  });
}
