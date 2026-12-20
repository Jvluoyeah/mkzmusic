import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/widgets/color_picker.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/skin_service.dart';

void main() {
  test('manual palette wins until skin selection', () async {
    SharedPreferences.setMockInitialValues({});
    await AppearanceNotifier.ensureInitialized();
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final a = c.read(appearanceProvider.notifier);
    await a.setFollowCoverColor(true);
    await a.setSchemeStyle(ColorSchemeStyle.monochrome);
    await a.setColorPreset('azure');
    final saved = AppearanceNotifier.loadInitialState();
    expect(saved.followCoverColor, false);
    expect(saved.schemeStyle, ColorSchemeStyle.tonalSpot);
    expect(saved.seedColor, const Color(0xff2563eb));
    expect(saved.overrideSkinColors, true);
    await c.read(skinProvider.notifier).selectSkin('phase-39');
    expect(c.read(appearanceProvider).overrideSkinColors, false);
    await a.setCustomColor(Colors.red);
    expect(c.read(appearanceProvider).overrideSkinColors, true);
  });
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
