import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/lyric_look.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/widgets/player_sheets.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await lyricLook.load();
  });
  test('overlay presets survive reload and reset independently', () async {
    await lyricLook.set('taskbar', 'fontSize', 19.0);
    await lyricLook.set('vertical', 'ink', 0xffffdc91);
    final restored = LyricLook();
    await restored.load();
    expect(restored.values('taskbar', menu: false)['fontSize'], 19.0);
    expect(restored.values('floating', menu: false)['ink'], 0);
    await restored.reset('taskbar');
    expect(restored.values('taskbar', menu: false)['fontSize'], 16.0);
    expect(restored.values('taskbar', menu: true)['fontSize'], 13.0);
    expect(
      restored.values('taskbar', menu: true),
      isNot(contains('crossSize')),
    );
    expect(restored.values('vertical', menu: false)['ink'], 0xffffdc91);
  });
  testWidgets('narrow style controls wrap and persist changes', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 250,
              child: LyricLookPicker(
                mode: DesktopLyricsMode.vertical,
                enabled: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(lyricLook.values('vertical', menu: false)['bold'], 1);
    expect(find.text('顶部'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
