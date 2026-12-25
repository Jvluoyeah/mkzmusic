import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/widgets/apple_now_playing_backdrop.dart';
import 'package:mikazsukis_playlist/widgets/liquid_glass_control.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Liquid Glass optical tint & Apple-style control', () {
    test('resolveSettings scales opacity and blur monotonically with tint', () {
      final clear = Md3eLiquidGlass.resolveSettings(
        level: LiquidGlassLevel.standard,
        tint: 0.0,
        baseColor: Colors.white,
        isDark: false,
      );
      final balanced = Md3eLiquidGlass.resolveSettings(
        level: LiquidGlassLevel.standard,
        tint: 0.5,
        baseColor: Colors.white,
        isDark: false,
      );
      final frosted = Md3eLiquidGlass.resolveSettings(
        level: LiquidGlassLevel.standard,
        tint: 1.0,
        baseColor: Colors.white,
        isDark: false,
      );

      expect(clear.glassColor.a, lessThan(balanced.glassColor.a));
      expect(balanced.glassColor.a, lessThan(frosted.glassColor.a));
      expect(clear.blur, lessThan(balanced.blur));
      expect(balanced.blur, lessThan(frosted.blur));
      expect(clear.lightIntensity, greaterThan(frosted.lightIntensity));
      // Bounded values even for out-of-range input
      final clampedHigh = Md3eLiquidGlass.resolveSettings(
        level: LiquidGlassLevel.ultra,
        tint: 5.0,
        baseColor: Colors.black,
        isDark: true,
      );
      expect(clampedHigh.glassColor.a, lessThanOrEqualTo(0.88));
      expect(clampedHigh.blur, lessThanOrEqualTo(20.0));
    });

    test('AppearanceNotifier persists tint and wakes glass from off state',
        () async {
      SharedPreferences.setMockInitialValues({});
      await AppearanceNotifier.ensureInitialized();
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(appearanceProvider.notifier);
      await notifier.setLiquidGlassLevel(LiquidGlassLevel.off);
      expect(container.read(appearanceProvider).liquidGlassLevel,
          LiquidGlassLevel.off);

      // Dragging slider (persist: false) then releasing (persist: true) must
      // persist BOTH tint and awakened liquidGlassLevel.
      await notifier.setLiquidGlassTint(0.65, persist: false);
      expect(container.read(appearanceProvider).liquidGlassLevel,
          LiquidGlassLevel.standard);
      await notifier.setLiquidGlassTint(0.82, persist: true);
      final state = container.read(appearanceProvider);
      expect(state.liquidGlassTint, closeTo(0.82, 0.001));
      expect(state.liquidGlassLevel, LiquidGlassLevel.standard);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('ui_liquid_glass_tint'), closeTo(0.82, 0.001));
      expect(prefs.getString('ui_liquid_glass_level'), 'standard');
    });

    testWidgets(
      'Md3eLiquidGlassControl renders live preview, updates tint via slider & icons, and fits wide + narrow layouts',
      (tester) async {
        for (final size in [const Size(820, 600), const Size(360, 720)]) {
          await tester.binding.setSurfaceSize(size);
          var level = LiquidGlassLevel.standard;
          var tint = 0.45;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) => SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Md3eLiquidGlassControl(
                      level: level,
                      tint: tint,
                      onLevelChanged: (l) => setState(() => level = l),
                      onTintChanged: (v) => setState(() => tint = v),
                      onTintChangeEnd: (v) => setState(() => tint = v),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('春が灯り - When Spring Glows'), findsOneWidget);
          expect(find.text('搜索'), findsOneWidget);
          expect(find.byType(Md3eLiquidGlass), findsNWidgets(3));
          expect(find.byType(Slider), findsOneWidget);
          final clipRect = tester.getRect(find.byType(ClipRRect).first);
          final imageRect = tester.getRect(find.byType(Image));
          expect(imageRect.width, closeTo(clipRect.width, 1.0));

          // Tap clear glass icon (left) -> jumps to 0.0
          await tester.tap(find.byTooltip('清透玻璃'));
          await tester.pumpAndSettle();
          expect(tint, 0.0);
          expect(find.text('通透 · 0%'), findsOneWidget);

          // Tap frosted glass icon (right) -> jumps to 1.0
          await tester.tap(find.byTooltip('柔雾磨砂'));
          await tester.pumpAndSettle();
          expect(tint, 1.0);
          expect(find.text('磨砂 · 100%'), findsOneWidget);

          // Switch quality to off
          await tester.tap(find.text('无'));
          await tester.pumpAndSettle();
          expect(level, LiquidGlassLevel.off);
          expect(find.text('已关闭模糊'), findsOneWidget);

          expect(tester.takeException(), isNull);
        }
        await tester.binding.setSurfaceSize(null);
      },
    );

    testWidgets(
      'showMd3eGlassToast wraps overlay text in Material with TextDecoration.none',
      (tester) async {
        late BuildContext captured;
        await tester.pumpWidget(
          MaterialApp(
            home: Md3eGlassScope(
              level: LiquidGlassLevel.standard,
              tint: 0.45,
              child: Scaffold(
                body: Builder(
                  builder: (context) {
                    captured = context;
                    return const SizedBox.expand();
                  },
                ),
              ),
            ),
          ),
        );

        showMd3eGlassToast(
          captured,
          '已设为下一首播放：《测试曲目》',
          duration: const Duration(milliseconds: 500),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        final textFinder = find.text('已设为下一首播放：《测试曲目》');
        expect(textFinder, findsOneWidget);
        final textWidget = tester.widget<Text>(textFinder);
        expect(textWidget.style?.decoration, TextDecoration.none);
        expect(
          find.ancestor(of: textFinder, matching: find.byType(Material)),
          findsWidgets,
        );

        // Wait for auto-dismiss timer + reverse animation to finish cleanly
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        expect(textFinder, findsNothing);
      },
    );

    test('buildAppleNowPlayingTheme caches ThemeData by seed color', () {
      final t1 = buildAppleNowPlayingTheme(const Color(0xFF1ED760));
      final t2 = buildAppleNowPlayingTheme(const Color(0xFF1ED760));
      final t3 = buildAppleNowPlayingTheme(const Color(0xFFE60026));
      expect(identical(t1, t2), isTrue);
      expect(identical(t1, t3), isFalse);
    });

    testWidgets(
      'showMd3eGlassToast does not subscribe caller context to Md3eGlassScope',
      (tester) async {
        late BuildContext captured;
        var hostBuilds = 0;
        late StateSetter setScope;
        var tint = 0.45;
        final childHost = Scaffold(
          body: Builder(
            builder: (context) {
              hostBuilds++;
              captured = context;
              return const SizedBox.expand();
            },
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (_, setState) {
                setScope = setState;
                return Md3eGlassScope(
                  level: LiquidGlassLevel.standard,
                  tint: tint,
                  child: childHost,
                );
              },
            ),
          ),
        );
        expect(hostBuilds, 1);

        showMd3eGlassToast(
          captured,
          '测试隔离提示',
          duration: const Duration(milliseconds: 200),
        );
        await tester.pump();
        setScope(() => tint = 0.88);
        await tester.pump();
        expect(hostBuilds, 1);

        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
      },
    );
  });
}
