import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/common/values/app_theme.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';

void main() {
  test('Md3eSpringCurve starts at 0, ends at 1, and spatial allows overshoot', () {
    expect(Md3eMotion.spatialDefault.transform(0.0), 0.0);
    expect(Md3eMotion.spatialDefault.transform(1.0), 1.0);
    expect(Md3eMotion.effectsDefault.transform(0.0), 0.0);
    expect(Md3eMotion.effectsDefault.transform(1.0), 1.0);

    // Spatial spring (dampingRatio < 1.0) overshoots slightly past 1.0.
    final spatialSamples = List.generate(
      20,
      (i) => Md3eMotion.spatialDefault.transform(i / 20),
    );
    expect(spatialSamples.any((v) => v > 1.0), isTrue);

    // Effects spring (dampingRatio = 1.0) is critically damped with no overshoot.
    final effectsSamples = List.generate(
      20,
      (i) => Md3eMotion.effectsDefault.transform(i / 20),
    );
    expect(effectsSamples.every((v) => v <= 1.0001), isTrue);
  });

  test('AppTheme uses Material 3, emphasized typography, and shape morphing', () {
    final light = AppTheme.buildLight();
    expect(light.useMaterial3, isTrue);
    expect(light.textTheme.headlineSmall?.fontWeight, FontWeight.w800);
    final restShape = light.filledButtonTheme.style?.shape?.resolve({});
    final pressedShape = light.filledButtonTheme.style?.shape?.resolve({
      WidgetState.pressed,
    });
    expect(restShape, isA<StadiumBorder>());
    expect(pressedShape, isA<RoundedRectangleBorder>());
  });

  testWidgets('Md3eConnectedButtonGroup, SplitButton, FloatingToolbar, and WavyProgress work', (
    tester,
  ) async {
    String selectedSeg = 'a';
    int splitPrimary = 0;
    int splitTrailing = 0;
    int navIndex = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildDark(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                Md3eConnectedButtonGroup<String>(
                  selected: selectedSeg,
                  segments: const [
                    Md3eSegment(value: 'a', label: '选项A'),
                    Md3eSegment(value: 'b', label: '选项B'),
                  ],
                  onSelected: (v) => setState(() => selectedSeg = v),
                ),
                Md3eSplitButton(
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: '播放',
                  onPressed: () => splitPrimary++,
                  trailingIcon: const Icon(Icons.shuffle_rounded),
                  trailingTooltip: '随机',
                  onTrailingPressed: () => splitTrailing++,
                ),
                const Md3eWavyProgressIndicator(value: 0.5, animate: false),
                const Md3eMorphingLoader(size: 32),
              ],
            ),
          ),
          bottomNavigationBar: StatefulBuilder(
            builder: (context, setState) => Md3eFloatingToolbar(
              selectedIndex: navIndex,
              onSelected: (i) => setState(() => navIndex = i),
              items: const [
                Md3eToolbarItem(
                  icon: Icons.home_outlined,
                  selectedIcon: Icons.home_rounded,
                  label: '发现',
                ),
                Md3eToolbarItem(
                  icon: Icons.search_outlined,
                  selectedIcon: Icons.search_rounded,
                  label: '搜索',
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('选项B'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(selectedSeg, 'b');

    await tester.tap(find.text('播放'));
    await tester.tap(find.byTooltip('随机'));
    expect(splitPrimary, 1);
    expect(splitTrailing, 1);

    await tester.tap(find.text('搜索').first);
    await tester.pump(const Duration(milliseconds: 50));
    expect(navIndex, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('showMd3eGlassMenu clamps inside viewport and returns selected value', (
    tester,
  ) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildDark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  picked = await showMd3eGlassMenu<String>(
                    context: context,
                    // Trigger near the bottom-right corner to verify upward/leftward flip.
                    globalPosition: const Offset(790, 590),
                    items: const [
                      Md3eMenuItem(
                        value: 'play',
                        icon: Icons.play_arrow_rounded,
                        label: '立即播放',
                      ),
                      Md3eMenuDivider(),
                      Md3eMenuItem(
                        value: 'copy',
                        icon: Icons.copy_rounded,
                        label: '复制链接',
                      ),
                    ],
                  );
                },
                child: const Text('打开菜单'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开菜单'));
    await tester.pumpAndSettle();

    final menuFinder = find.byType(Md3eLiquidGlass);
    expect(menuFinder, findsOneWidget);
    final rect = tester.getRect(menuFinder);
    expect(rect.left, greaterThanOrEqualTo(14.0));
    expect(rect.top, greaterThanOrEqualTo(14.0));
    expect(rect.right, lessThanOrEqualTo(800.0 - 14.0));
    expect(rect.bottom, lessThanOrEqualTo(600.0 - 14.0));

    await tester.tap(find.text('复制链接'));
    await tester.pumpAndSettle();
    expect(picked, 'copy');
    expect(tester.takeException(), isNull);
  });

  test('Switch, FilledButton, and Slider stay visible on white-light and black-dark themes', () {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance() + 0.05;
      final lb = b.computeLuminance() + 0.05;
      return la > lb ? la / lb : lb / la;
    }

    final whiteLight = AppTheme.buildLight(
      seedColor: Colors.white,
      overrideSkinColors: true,
    );
    final blackDark = AppTheme.buildDark(
      seedColor: Colors.black,
      overrideSkinColors: true,
    );

    for (final theme in [whiteLight, blackDark]) {
      final surface = theme.colorScheme.surface;
      final switchTrack = theme.switchTheme.trackColor?.resolve({
        WidgetState.selected,
      });
      final switchThumb = theme.switchTheme.thumbColor?.resolve({
        WidgetState.selected,
      });
      final btnBg = theme.filledButtonTheme.style?.backgroundColor?.resolve({});
      final btnFg = theme.filledButtonTheme.style?.foregroundColor?.resolve({});

      expect(switchTrack, isNotNull);
      expect(switchThumb, isNotNull);
      expect(btnBg, isNotNull);
      expect(btnFg, isNotNull);
      expect(contrast(switchTrack!, surface), greaterThanOrEqualTo(3.0));
      expect(contrast(switchTrack, switchThumb!), greaterThanOrEqualTo(4.5));
      expect(contrast(btnBg!, surface), greaterThanOrEqualTo(3.0));
      expect(contrast(btnBg, btnFg!), greaterThanOrEqualTo(4.5));
    }
  });

  testWidgets('Md3eGlassScope switches BackdropFilter off/standard/ultra and fixed bar works', (
    tester,
  ) async {
    int selected = 0;
    for (final level in LiquidGlassLevel.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildLight(),
          home: Md3eGlassScope(
            level: level,
            child: Scaffold(
              body: const Center(child: Md3eFloatingBackButton()),
              bottomNavigationBar: Md3eFloatingToolbar(
                style: level == LiquidGlassLevel.off
                    ? BottomBarStyle.fixed
                    : BottomBarStyle.floating,
                selectedIndex: selected,
                onSelected: (i) => selected = i,
                items: const [
                  Md3eToolbarItem(
                    icon: Icons.home_outlined,
                    selectedIcon: Icons.home_rounded,
                    label: '发现',
                  ),
                  Md3eToolbarItem(
                    icon: Icons.settings_outlined,
                    selectedIcon: Icons.settings_rounded,
                    label: '设置',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      if (level == LiquidGlassLevel.off) {
        expect(find.byType(AdaptiveGlass), findsNothing);
      } else {
        expect(find.byType(AdaptiveGlass), findsWidgets);
        expect(find.byType(GlassTabBar), findsOneWidget);
      }
    }

    await tester.tap(find.text('设置').first);
    await tester.pump(const Duration(milliseconds: 50));
    expect(selected, 1);
    expect(tester.takeException(), isNull);
  });

  test('AppTheme caches identical ThemeData for repeated seed/style calls', () {
    final l1 = AppTheme.buildLight(seedColor: const Color(0xFF1ED760));
    final l2 = AppTheme.buildLight(seedColor: const Color(0xFF1ED760));
    final l3 = AppTheme.buildLight(seedColor: const Color(0xFF39C5BB));
    expect(identical(l1, l2), isTrue);
    expect(identical(l1, l3), isFalse);

    final d1 = AppTheme.buildDark(seedColor: const Color(0xFF1ED760));
    final d2 = AppTheme.buildDark(seedColor: const Color(0xFF1ED760));
    expect(identical(d1, d2), isTrue);
  });

  testWidgets('Md3eSectionHeader gives title full available width before trailing', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildLight(),
        home: const Scaffold(
          body: SizedBox(
            width: 320,
            child: Md3eSectionHeader(
              icon: Icons.music_note_rounded,
              title: '这是一段比较长的分区标题文字测试',
              badge: '35',
              trailing: Text('更多'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final titleWidth = tester.getSize(find.text('这是一段比较长的分区标题文字测试')).width;
    expect(titleWidth, greaterThan(180));
    expect(tester.takeException(), isNull);
  });
}
