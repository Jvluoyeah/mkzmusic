import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/widgets/color_picker.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/common/values/app_theme.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/skin_service.dart';

void main() {
  test('manual theme keeps the chosen RGB and readable foreground', () {
    for (final seed in [
      ...kThemeColorPresets.map((preset) => preset.color),
      const Color(0xff123456),
      Colors.black,
      Colors.white,
    ]) {
      for (final build in [AppTheme.buildLight, AppTheme.buildDark]) {
        for (final style in ColorSchemeStyle.values) {
          if (style == ColorSchemeStyle.monochrome) continue;
          final cs = build(
            seedColor: seed,
            schemeStyle: style,
            overrideSkinColors: true,
          ).colorScheme;
          expect(cs.primary, seed, reason: '${style.name} ${cs.brightness}');
          final ink = cs.accentInk.computeLuminance() + .05;
          final surface = cs.surface.computeLuminance() + .05;
          expect(
            ink > surface ? ink / surface : surface / ink,
            greaterThanOrEqualTo(4.5),
          );
          final values = [
            cs.primary.computeLuminance(),
            cs.onPrimary.computeLuminance(),
          ]..sort();
          expect(
            (values.last + .05) / (values.first + .05),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    }
  });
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
    await a.setFollowCoverColor(true);
    await c.read(skinProvider.notifier).selectSkin('phase-39');
    expect(AppearanceNotifier.loadInitialState().followCoverColor, false);
    expect(c.read(appearanceProvider).overrideSkinColors, false);
    await a.setCustomColor(const Color(0xffec4899));
    final restored = AppearanceNotifier.loadInitialState();
    final dark = AppTheme.buildDark(
      skin: c.read(skinProvider).activeSkin,
      seedColor: restored.seedColor,
      overrideSkinColors: restored.overrideSkinColors,
      schemeStyle: restored.schemeStyle,
    );
    expect(dark.colorScheme.primary, const Color(0xffec4899));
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

  testWidgets('color wheel vertical drag updates hue instead of scrolling dialog', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Color? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await pickAppColor(context, Colors.red);
              },
              child: const Text('open-wheel'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open-wheel'));
    await tester.pumpAndSettle();
    final surface = find.byKey(const ValueKey('color-surface'));
    expect(surface, findsOneWidget);
    final rect = tester.getRect(surface);
    // Drag vertically from near top of wheel to near bottom (green/cyan -> magenta/blue)
    await tester.dragFrom(
      Offset(rect.center.dx, rect.top + 16),
      Offset(0, rect.height - 32),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result, isNot(Colors.red));
  });
}
