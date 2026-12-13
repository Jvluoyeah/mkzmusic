import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/widgets/player_sheets.dart';

void main() {
  testWidgets('taskbar sizing is independent, bounded and persistent', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await AppearanceNotifier.ensureInitialized();
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    final settings = scope.read(appearanceProvider.notifier);
    await settings.setDesktopLyricsFontSize(34);
    await settings.setLyricWidth(64);
    await settings.setDesktopLyricsMode(DesktopLyricsMode.taskbar);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: const MaterialApp(home: Scaffold(body: LyricSizePicker())),
      ),
    );
    expect(find.text('任务栏高度的 40%'), findsOneWidget);
    await settings.setTaskbarFontPercent(85);
    await t.pumpAndSettle();
    expect(find.text('任务栏高度的 60%'), findsOneWidget);
    await settings.setTaskbarFontPercent(25);
    expect(scope.read(appearanceProvider).taskbarFontPercent, 30);
    await settings.setTaskbarFontPercent(46);
    expect(scope.read(appearanceProvider).lyricWidth, 0);
    await settings.setLyricWidth(28);
    final restored = ProviderContainer();
    addTearDown(restored.dispose);
    expect(restored.read(appearanceProvider).taskbarFontPercent, 46);
    expect(restored.read(appearanceProvider).taskbarWidth, 28);
    expect(restored.read(appearanceProvider).floatingWidth, 64);
    await t.tap(find.byTooltip('恢复自动宽度'));
    await t.pumpAndSettle();
    expect(scope.read(appearanceProvider).taskbarWidth, 0);
    await t.tap(find.byTooltip('恢复推荐字号（40%）'));
    await t.pumpAndSettle();
    expect(find.text('任务栏高度的 40%'), findsOneWidget);
    await settings.setDesktopLyricsMode(DesktopLyricsMode.floating);
    await t.pumpAndSettle();
    expect(scope.read(appearanceProvider).lyricWidth, 64);
    expect(find.text('悬浮字号 34 px'), findsOneWidget);
  });
}
