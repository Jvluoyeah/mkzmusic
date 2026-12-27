import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/core/motion/motion.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MotionNotifier.resetForTest();
  });

  group('MotionPresets & Speed Scaling', () {
    test('defaults to Natural style and Fluid has lower damping ratio', () {
      const defaults = MotionSettings();
      expect(defaults.style, MotionStyle.natural);
      expect(defaults.speedScale, 1.0);
      expect(defaults.reduceMotion, ReduceMotionMode.system);
      expect(defaults.lyricsTransitionEnabled, isTrue);
      expect(defaults.gesturePhysicsEnabled, isTrue);

      for (final scene in MotionScene.values) {
        final nat = MotionPresets.specFor(scene, style: MotionStyle.natural);
        final flu = MotionPresets.specFor(scene, style: MotionStyle.fluid);
        expect(nat.mass, 1.0);
        expect(flu.mass, 1.0);
        expect(flu.dampingRatio, lessThan(nat.dampingRatio));
      }
    });

    test('speed multiplier preserves exact damping ratio via k*s^2, c*s', () {
      final base = MotionPresets.specFor(
        MotionScene.playerExpand,
        style: MotionStyle.fluid,
        speedScale: 1.0,
      );
      final fast = MotionPresets.specFor(
        MotionScene.playerExpand,
        style: MotionStyle.fluid,
        speedScale: 2.0,
      );
      final slow = MotionPresets.specFor(
        MotionScene.playerExpand,
        style: MotionStyle.fluid,
        speedScale: 0.5,
      );

      expect(fast.stiffness, closeTo(base.stiffness * 4.0, 1e-6));
      expect(fast.damping, closeTo(base.damping * 2.0, 1e-6));
      expect(fast.dampingRatio, closeTo(base.dampingRatio, 1e-6));

      expect(slow.stiffness, closeTo(base.stiffness * 0.25, 1e-6));
      expect(slow.damping, closeTo(base.damping * 0.5, 1e-6));
      expect(slow.dampingRatio, closeTo(base.dampingRatio, 1e-6));
    });

    test('lyrics scroll duration is decoupled from global speedScale', () {
      const slow = MotionThemeData(
        settings: MotionSettings(speedScale: 0.5),
      );
      const fast = MotionThemeData(
        settings: MotionSettings(speedScale: 2.0),
      );
      const disabled = MotionThemeData(
        settings: MotionSettings(lyricsTransitionEnabled: false),
      );

      expect(slow.lyricsScrollDuration, MotionPresets.lyricsScroll);
      expect(fast.lyricsScrollDuration, MotionPresets.lyricsScroll);
      expect(disabled.lyricsScrollDuration, Duration.zero);
    });

    test('ReduceMotionMode overrides platform reduce-motion flag cleanly', () {
      const sysFollow = MotionThemeData(
        settings: MotionSettings(reduceMotion: ReduceMotionMode.system),
        systemReduceMotion: true,
      );
      const forceOn = MotionThemeData(
        settings: MotionSettings(reduceMotion: ReduceMotionMode.on),
        systemReduceMotion: false,
      );
      const forceOff = MotionThemeData(
        settings: MotionSettings(reduceMotion: ReduceMotionMode.off),
        systemReduceMotion: true,
      );

      expect(sysFollow.isReduced, isTrue);
      expect(forceOn.isReduced, isTrue);
      expect(forceOff.isReduced, isFalse);
      expect(forceOn.gesturePhysicsEnabled, isFalse);
    });
  });

  group('MotionNotifier Persistence', () {
    test('persists and reloads Natural/Fluid, speed, and toggles', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(motionProvider.notifier);
      await notifier.setStyle(MotionStyle.fluid);
      await notifier.setSpeedScale(1.6);
      await notifier.setReduceMotion(ReduceMotionMode.on);
      await notifier.setLyricsTransitionEnabled(false);
      await notifier.setGesturePhysicsEnabled(false);

      MotionNotifier.resetForTest();
      await MotionNotifier.ensureInitialized();
      final reloaded = MotionNotifier.current;
      expect(reloaded.style, MotionStyle.fluid);
      expect(reloaded.speedScale, 1.6);
      expect(reloaded.reduceMotion, ReduceMotionMode.on);
      expect(reloaded.lyricsTransitionEnabled, isFalse);
      expect(reloaded.gesturePhysicsEnabled, isFalse);
    });
  });

  group('MotionController & Physics Widgets', () {
    testWidgets('MotionController preserves velocity across mid-flight reversal', (
      tester,
    ) async {
      late MotionController ctrl;
      await tester.pumpWidget(
        MaterialApp(
          home: _MotionControllerHarness(
            onCreated: (c) => ctrl = c,
          ),
        ),
      );

      const fluidTheme = MotionThemeData(
        settings: MotionSettings(style: MotionStyle.fluid),
      );

      ctrl.animateTo(1.0, scene: MotionScene.navSwitch, theme: fluidTheme);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      final midValue = ctrl.value;
      expect(midValue, greaterThan(0.0));
      expect(midValue, lessThan(1.0));
      expect(ctrl.velocity, greaterThan(0.0));

      // Interrupt mid-flight back toward 0.0: position must not snap backward
      // and live velocity carries momentum smoothly before reversing.
      ctrl.animateTo(0.0, scene: MotionScene.navSwitch, theme: fluidTheme);
      expect(ctrl.value, closeTo(midValue, 1e-5));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(ctrl.value, greaterThan(midValue));
      await tester.pumpAndSettle();
      expect(ctrl.value, closeTo(0.0, 0.01));
      expect(ctrl.isAnimating, isFalse);
    });

    testWidgets('MotionDragDismissContainer bounces back on small drag and dismisses on fling', (
      tester,
    ) async {
      var dismissed = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: MotionTheme(
            data: const MotionThemeData(
              settings: MotionSettings(style: MotionStyle.fluid),
            ),
            child: Scaffold(
              body: MotionDragDismissContainer(
                onDismiss: () => dismissed++,
                child: const ColoredBox(
                  color: Colors.black,
                  child: Center(child: Text('Player')),
                ),
              ),
            ),
          ),
        ),
      );

      // Small drag (< 26% height): springs back cleanly without dismissing.
      await tester.drag(find.text('Player'), const Offset(0, 60));
      await tester.pumpAndSettle();
      expect(dismissed, 0);

      // Strong downward fling: inherits velocity and invokes onDismiss.
      await tester.fling(find.text('Player'), const Offset(0, 260), 1400);
      await tester.pumpAndSettle();
      expect(dismissed, 1);
    });

    testWidgets('Md3eDesktopGlassRail handles rapid tab switches in Natural and Fluid', (
      tester,
    ) async {
      var index = 0;
      var style = MotionStyle.natural;
      late StateSetter setLocalState;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              setLocalState = setState;
              return MotionTheme(
                data: MotionThemeData(settings: MotionSettings(style: style)),
                child: Scaffold(
                  body: Md3eDesktopGlassRail(
                    selectedIndex: index,
                    onSelected: (i) => setState(() => index = i),
                    items: const [
                      Md3eToolbarItem(
                        icon: Icons.home_outlined,
                        selectedIcon: Icons.home,
                        label: '发现',
                      ),
                      Md3eToolbarItem(
                        icon: Icons.search,
                        selectedIcon: Icons.search,
                        label: '搜索',
                      ),
                      Md3eToolbarItem(
                        icon: Icons.podcasts,
                        selectedIcon: Icons.podcasts,
                        label: '一起听',
                      ),
                      Md3eToolbarItem(
                        icon: Icons.settings,
                        selectedIcon: Icons.settings,
                        label: '设置',
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );

      // Rapid interrupts mid-flight
      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tap(find.text('搜索'));
      await tester.pump(const Duration(milliseconds: 40));
      setLocalState(() => style = MotionStyle.fluid);
      await tester.tap(find.text('一起听'));
      await tester.pumpAndSettle();

      expect(index, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MotionPressScale and MotionFavoriteScale settle cleanly', (
      tester,
    ) async {
      var liked = false;
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              return MotionTheme(
                data: const MotionThemeData(
                  settings: MotionSettings(style: MotionStyle.fluid),
                ),
                child: Scaffold(
                  body: Center(
                    child: MotionPressScale(
                      onTap: () => setState(() {
                        tapped++;
                        liked = !liked;
                      }),
                      child: MotionFavoriteScale(
                        isLiked: liked,
                        child: Icon(
                          liked ? Icons.favorite : Icons.favorite_border,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.favorite_border));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byIcon(Icons.favorite));
      await tester.pumpAndSettle();

      expect(tapped, 2);
      expect(liked, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MotionPressScale never drops a single held tap on an inner InkWell', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: MotionTheme(
            data: const MotionThemeData(
              settings: MotionSettings(style: MotionStyle.fluid),
            ),
            child: Scaffold(
              body: Center(
                child: Md3eGlassIconButton(
                  icon: Icons.search,
                  onPressed: () => taps++,
                ),
              ),
            ),
          ),
        ),
      );

      // Simulate a real human click: pointer down -> hold 60ms while spring
      // animates -> pointer up. Must fire on the very first click!
      final center = tester.getCenter(find.byIcon(Icons.search));
      final gesture = await tester.startGesture(center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'MotionPressScale returns to 1.0 even if disabled on the same frame as pointer down',
      (tester) async {
        var enabled = true;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (_, setState) {
                rebuild = setState;
                return MotionTheme(
                  data: const MotionThemeData(
                    settings: MotionSettings(style: MotionStyle.fluid),
                  ),
                  child: Scaffold(
                    body: Center(
                      child: MotionPressScale(
                        enabled: enabled,
                        child: const SizedBox(
                          width: 80,
                          height: 40,
                          child: Text('press-me'),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );

        final gesture = await tester.startGesture(
          tester.getCenter(find.text('press-me')),
        );
        // Disable immediately on the same frame before first animation tick
        rebuild(() => enabled = false);
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        final transform = tester.widget<Transform>(
          find.ancestor(
            of: find.text('press-me'),
            matching: find.byType(Transform),
          ),
        );
        expect(transform.transform.getMaxScaleOnAxis(), closeTo(1.0, 0.005));
      },
    );

    testWidgets(
      'MotionDragDismissContainer respects canStartDrag and stays dismissed when popping route',
      (tester) async {
        var allowDrag = false;
        var dismissed = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        PageRouteBuilder<void>(
                          opaque: false,
                          transitionDuration: const Duration(milliseconds: 120),
                          reverseTransitionDuration: Duration.zero,
                          pageBuilder: (routeCtx, _, _) => MotionTheme(
                            data: const MotionThemeData(
                              settings: MotionSettings(style: MotionStyle.fluid),
                            ),
                            child: MotionDragDismissContainer(
                              canStartDrag: (_) => allowDrag,
                              onDismiss: () {
                                dismissed++;
                                Navigator.of(routeCtx).pop();
                              },
                              child: const Scaffold(
                                body: Center(child: Text('OverlayPlayer')),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    child: const Text('OpenPlayer'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OpenPlayer'));
        await tester.pumpAndSettle();
        expect(find.text('OverlayPlayer'), findsOneWidget);

        // Blocked region (e.g., seek bar / lyrics list / system gesture zone):
        // must not start drag or dismiss.
        await tester.fling(find.text('OverlayPlayer'), const Offset(0, 260), 1400);
        await tester.pumpAndSettle();
        expect(dismissed, 0);
        expect(find.text('OverlayPlayer'), findsOneWidget);

        // Allowed region: flinging downward dismisses and pops route cleanly
        // without snapping back.
        allowDrag = true;
        await tester.fling(find.text('OverlayPlayer'), const Offset(0, 280), 1500);
        await tester.pumpAndSettle();
        expect(dismissed, 1);
        expect(find.text('OverlayPlayer'), findsNothing);
        expect(find.text('OpenPlayer'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MotionSnapSheet snaps between detents, coordinates inner list scroll, and dismisses cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        Future<void> openSheet(BuildContext context) {
          return showMotionSnapSheet<void>(
            context: context,
            detents: const [0.55, 0.90],
            initialExtent: 0.55,
            builder: (ctx, scrollController) => Material(
              child: Column(
                children: [
                  const SizedBox(
                    height: 44,
                    child: Center(child: Text('SnapHeader')),
                  ),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollController,
                      itemCount: 30,
                      itemExtent: 48,
                      itemBuilder: (_, i) => ListTile(title: Text('Row $i')),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        await tester.pumpWidget(
          MaterialApp(
            home: MotionTheme(
              data: const MotionThemeData(
                settings: MotionSettings(style: MotionStyle.fluid),
              ),
              child: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: FilledButton(
                      onPressed: () => openSheet(context),
                      child: const Text('LaunchSnapSheet'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('LaunchSnapSheet'));
        await tester.pumpAndSettle();
        expect(find.text('SnapHeader'), findsOneWidget);

        // Initial detent ~55% of 800px = 440px (top at ~360px).
        final initialTop = tester.getTopLeft(find.text('SnapHeader')).dy;
        expect(initialTop, inInclusiveRange(340.0, 390.0));

        // Drag upward on header to snap to 90% detent (~top at ~80px).
        await tester.drag(find.text('SnapHeader'), const Offset(0, -260));
        await tester.pumpAndSettle();
        final expandedTop = tester.getTopLeft(find.text('SnapHeader')).dy;
        expect(expandedTop, lessThan(130.0));

        // Scrolling inside the list moves scroll offset instead of shrinking sheet.
        await tester.drag(find.text('Row 2'), const Offset(0, -220));
        await tester.pumpAndSettle();
        expect(find.text('Row 8'), findsOneWidget);
        expect(tester.getTopLeft(find.text('SnapHeader')).dy, lessThan(130.0));

        // Small downward pull on header at 90% bounces/snaps without dismissing.
        await tester.drag(find.text('SnapHeader'), const Offset(0, 60));
        await tester.pumpAndSettle();
        expect(find.text('SnapHeader'), findsOneWidget);

        // Pull back to lower detent, then fling down to dismiss completely.
        await tester.drag(find.text('SnapHeader'), const Offset(0, 260));
        await tester.pumpAndSettle();
        expect(find.text('SnapHeader'), findsOneWidget);

        await tester.fling(find.text('SnapHeader'), const Offset(0, 280), 1400);
        await tester.pumpAndSettle();
        expect(find.text('SnapHeader'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MotionSnapSheet respects ReduceMotionMode and closes on barrier tap',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: MotionTheme(
              data: const MotionThemeData(
                settings: MotionSettings(reduceMotion: ReduceMotionMode.on),
              ),
              child: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: FilledButton(
                      onPressed: () => showMotionSnapSheet<void>(
                        context: context,
                        builder: (ctx, _) => const Material(
                          child: SizedBox(
                            height: 220,
                            child: Center(child: Text('ReducedSheet')),
                          ),
                        ),
                      ),
                      child: const Text('OpenReduced'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OpenReduced'));
        await tester.pumpAndSettle();
        expect(find.text('ReducedSheet'), findsOneWidget);

        // Tap near top barrier to dismiss cleanly.
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
        expect(find.text('ReducedSheet'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _MotionControllerHarness extends StatefulWidget {
  final ValueChanged<MotionController> onCreated;
  const _MotionControllerHarness({required this.onCreated});

  @override
  State<_MotionControllerHarness> createState() =>
      _MotionControllerHarnessState();
}

class _MotionControllerHarnessState extends State<_MotionControllerHarness>
    with SingleTickerProviderStateMixin {
  late final MotionController _ctrl = MotionController(
    vsync: this,
    value: 0.0,
    initialScene: MotionScene.navSwitch,
  );

  @override
  void initState() {
    super.initState();
    widget.onCreated(_ctrl);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
