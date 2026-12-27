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

  testWidgets(
    'Md3eConnectedButtonGroup fits 4 segments cleanly inside narrow mobile card and clips 5+ segments',
    (tester) async {
      String selected4 = 'expressive';
      String selected5 = 's1';
      final cardKey = GlobalKey();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildDark(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                key: cardKey,
                width: 316,
                child: StatefulBuilder(
                  builder: (context, setState) => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Md3eConnectedButtonGroup<String>(
                        expand: true,
                        selected: selected4,
                        segments: const [
                          Md3eSegment(value: 'expressive', label: '灵动表现'),
                          Md3eSegment(value: 'vibrant', label: '鲜明撞色'),
                          Md3eSegment(value: 'tonal', label: '柔和雅致'),
                          Md3eSegment(value: 'mono', label: '极简黑白'),
                        ],
                        onSelected: (v) => setState(() => selected4 = v),
                      ),
                      const SizedBox(height: 12),
                      Md3eConnectedButtonGroup<String>(
                        selected: selected5,
                        segments: const [
                          Md3eSegment(value: 's1', label: '单曲'),
                          Md3eSegment(value: 's2', label: '歌单'),
                          Md3eSegment(value: 's3', label: '歌手'),
                          Md3eSegment(value: 's4', label: '专辑'),
                          Md3eSegment(value: 's5', label: '歌词'),
                        ],
                        onSelected: (v) => setState(() => selected5 = v),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cardRect = tester.getRect(find.byKey(cardKey));
      for (final label in const ['灵动表现', '鲜明撞色', '柔和雅致', '极简黑白']) {
        final r = tester.getRect(find.text(label));
        expect(r.left, greaterThanOrEqualTo(cardRect.left - 0.5));
        expect(r.right, lessThanOrEqualTo(cardRect.right + 0.5));
      }

      await tester.tap(find.text('极简黑白'));
      await tester.pumpAndSettle();
      expect(selected4, 'mono');

      // 5-item group falls back to horizontal scroll with strict hard-edge clipping.
      final scrollView = tester.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView),
      );
      expect(scrollView.clipBehavior, Clip.hardEdge);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Md3eFloatingToolbar preserves Android system left/right edge-back gesture zones',
    (tester) async {
      int selected = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildDark(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(400, 800),
              systemGestureInsets: EdgeInsets.only(left: 28, right: 28),
            ),
            child: Md3eGlassScope(
              level: LiquidGlassLevel.off,
              child: Scaffold(
                body: const SizedBox.expand(),
                bottomNavigationBar: StatefulBuilder(
                  builder: (context, setState) => Md3eFloatingToolbar(
                    selectedIndex: selected,
                    onSelected: (i) => setState(() => selected = i),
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
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Drag starting inside the left 28px Android system edge-back zone
      // must NOT hijack tab switching on the dock.
      final dockRect = tester.getRect(find.byType(Md3eFloatingToolbar));
      await tester.dragFrom(
        Offset(10, dockRect.center.dy),
        const Offset(240, 0),
      );
      await tester.pumpAndSettle();
      expect(selected, 0);

      // Normal tap on tab works immediately.
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      expect(selected, 2);
      expect(tester.takeException(), isNull);
    },
  );

  test('squircleShape and AppLayoutMetrics produce continuous curves and responsive tokens', () {
    expect(squircleShape(0), isA<RoundedRectangleBorder>());
    expect(squircleShape(8), isA<RoundedRectangleBorder>());
    expect(squircleShape(999), isA<StadiumBorder>());

    final cardShape = squircleShape(24);
    expect(cardShape, isA<ContinuousRectangleBorder>());
    final continuous = cardShape as ContinuousRectangleBorder;
    expect(continuous.borderRadius, BorderRadius.circular(24 * 1.9));

    final sheetShape = squircleShapeFromBorderRadius(
      const BorderRadius.vertical(top: Radius.circular(28)),
    );
    expect(sheetShape, isA<ContinuousRectangleBorder>());
    final sheetRadius =
        (sheetShape as ContinuousRectangleBorder).borderRadius as BorderRadius;
    expect(sheetRadius.topLeft.x, closeTo(28 * 1.9, 0.01));
    expect(sheetRadius.bottomLeft, Radius.zero);

    final mobile = AppLayoutMetrics.forWidth(360);
    final desktop = AppLayoutMetrics.forWidth(1200);
    expect(mobile.compact, isTrue);
    expect(mobile.pageHorizontal, 12.0);
    expect(mobile.cardPadding, lessThan(desktop.cardPadding));
    expect(desktop.compact, isFalse);
    expect(desktop.pageHorizontal, 24.0);
  });

  test('AppTheme uses Squircle shapes and 4-level surface luminance separation', () {
    for (final style in ColorSchemeStyle.values) {
      final dark = AppTheme.buildDark(schemeStyle: style);
      final light = AppTheme.buildLight(schemeStyle: style);

      expect(dark.cardTheme.shape, isA<ContinuousRectangleBorder>());
      expect(dark.dialogTheme.shape, isA<ContinuousRectangleBorder>());
      expect(dark.bottomSheetTheme.shape, isA<ContinuousRectangleBorder>());
      expect(light.cardTheme.shape, isA<ContinuousRectangleBorder>());

      // Dark mode: L0 surface < L1 card < L2 nested < L3 highest
      final dcs = dark.colorScheme;
      expect(
        dcs.surface.computeLuminance(),
        lessThan(dcs.surfaceContainerLow.computeLuminance()),
        reason: 'dark ${style.name}: L0 < L1',
      );
      expect(
        dcs.surfaceContainerLow.computeLuminance(),
        lessThan(dcs.surfaceContainerHigh.computeLuminance()),
        reason: 'dark ${style.name}: L1 < L2',
      );
      expect(
        dcs.surfaceContainerHigh.computeLuminance(),
        lessThan(dcs.surfaceContainerHighest.computeLuminance()),
        reason: 'dark ${style.name}: L2 < L3',
      );

      // Light mode: L1 card floats brighter above L0 canvas, L2/L3 step deeper
      final lcs = light.colorScheme;
      expect(
        lcs.surfaceContainerLow.computeLuminance(),
        greaterThan(lcs.surface.computeLuminance()),
        reason: 'light ${style.name}: L1 card brighter than L0 canvas',
      );
      expect(
        lcs.surface.computeLuminance(),
        greaterThan(lcs.surfaceContainerHigh.computeLuminance()),
        reason: 'light ${style.name}: L0 > L2 nested',
      );
      expect(
        lcs.surfaceContainerHigh.computeLuminance(),
        greaterThan(lcs.surfaceContainerHighest.computeLuminance()),
        reason: 'light ${style.name}: L2 > L3 highest',
      );
    }
  });

  testWidgets(
    'showMd3eGlassBottomSheet returns selected value and renders cleanly on 360px screen',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      String? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildDark(),
          home: Md3eGlassScope(
            level: LiquidGlassLevel.off,
            child: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: FilledButton(
                    onPressed: () async {
                      picked = await showMd3eGlassBottomSheet<String>(
                        context: context,
                        scrollBuilder: (ctx, controller) => ListView(
                          controller: controller,
                          shrinkWrap: true,
                          children: [
                            ListTile(
                              title: const Text('标准音质'),
                              onTap: () => Navigator.of(ctx).pop('standard'),
                            ),
                            ListTile(
                              title: const Text('无损音质'),
                              onTap: () => Navigator.of(ctx).pop('lossless'),
                            ),
                          ],
                        ),
                      );
                    },
                    child: const Text('打开面板'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开面板'));
      await tester.pumpAndSettle();
      expect(find.text('无损音质'), findsOneWidget);

      await tester.tap(find.text('无损音质'));
      await tester.pumpAndSettle();
      expect(picked, 'lossless');
      expect(find.text('无损音质'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'showMd3eGlassBottomSheet and showMd3eGlassMenu inherit local dark Theme inside light MaterialApp',
    (tester) async {
      Brightness? sheetBrightness;
      Brightness? menuBrightness;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildLight(),
          home: Theme(
            data: AppTheme.buildDark(),
            child: Builder(
              builder: (darkContext) => Scaffold(
                body: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton(
                      onPressed: () {
                        showMd3eGlassBottomSheet<void>(
                          context: darkContext,
                          builder: (ctx) {
                            sheetBrightness = Theme.of(ctx).brightness;
                            return const SizedBox(
                              height: 120,
                              child: Center(child: Text('DarkSheetContent')),
                            );
                          },
                        );
                      },
                      child: const Text('OpenDarkSheet'),
                    ),
                    FilledButton(
                      onPressed: () {
                        showMd3eGlassMenu<String>(
                          context: darkContext,
                          globalPosition: const Offset(200, 200),
                          items: [
                            Md3eMenuItem(
                              value: 'ok',
                              label: 'MenuAction',
                              leading: Builder(
                                builder: (ctx) {
                                  menuBrightness = Theme.of(ctx).brightness;
                                  return const Icon(Icons.check_rounded);
                                },
                              ),
                            ),
                          ],
                        );
                      },
                      child: const Text('OpenDarkMenu'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenDarkSheet'));
      await tester.pumpAndSettle();
      expect(find.text('DarkSheetContent'), findsOneWidget);
      expect(sheetBrightness, Brightness.dark);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.tap(find.text('OpenDarkMenu'));
      await tester.pumpAndSettle();
      expect(find.text('MenuAction'), findsOneWidget);
      expect(menuBrightness, Brightness.dark);
      await tester.tap(find.text('MenuAction'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
