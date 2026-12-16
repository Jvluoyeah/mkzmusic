import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/skin_model.dart';
import 'package:mikazsukis_playlist/common/skin_service.dart';
import 'package:mikazsukis_playlist/common/values/app_theme.dart';
import 'package:mikazsukis_playlist/widgets/skin_section.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('shipped example skin manifest parses cleanly', () {
    final file = File('docs/examples/midnight-vinyl/skin.json');
    expect(file.existsSync(), isTrue);
    final result = parseSkinJson(file.readAsStringSync());
    expect(result.isValid, isTrue, reason: result.errors.join('; '));
    expect(result.skin!.id, 'midnight-vinyl-example');
    expect(result.skin!.preferredMode, ThemeMode.dark);
    expect(result.skin!.palette.dark.primary, const Color(0xFFF2B84B));
    expect(result.skin!.shape.cardRadius, 18);
  });

  test('color parser and relative path guard reject unsafe values', () {
    expect(parseSkinColor('#f0a'), const Color(0xFFFF00AA));
    expect(parseSkinColor('#123456'), const Color(0xFF123456));
    expect(parseSkinColor('#80123456'), const Color(0x80123456));
    expect(parseSkinColor('0xABCDEF'), const Color(0xFFABCDEF));
    expect(parseSkinColor('not-a-color'), isNull);

    expect(isSafeSkinRelativePath('background.jpg'), isTrue);
    expect(isSafeSkinRelativePath('assets/bg.webp'), isTrue);
    expect(isSafeSkinRelativePath('../outside.png'), isFalse);
    expect(isSafeSkinRelativePath('/etc/passwd'), isFalse);
    expect(isSafeSkinRelativePath(r'C:\Windows\win.ini'), isFalse);
  });

  test('manifest validator reports schema, id, color, and path errors', () {
    final invalid = parseSkinManifest({
      'schemaVersion': 99,
      'id': 'default',
      'name': '',
      'mode': 'neon',
      'palette': {'seed': 'bad'},
      'surface': {'backgroundImage': '../escape.png'},
    });
    expect(invalid.isValid, isFalse);
    expect(invalid.errors.length, greaterThanOrEqualTo(5));
  });

  test('AppTheme applies Phase 39 overrides and bundles background asset', () {
    final skin = kBuiltInSkins.firstWhere((s) => s.id == 'phase-39');
    final dark = AppTheme.buildDark(skin: skin);
    final light = AppTheme.buildLight(skin: skin);
    final ext = dark.extension<AppSkinTheme>();
    expect(ext, isNotNull);
    expect(ext!.skinId, 'phase-39');
    expect(ext.cardRadius, 16);
    expect(ext.hasBackgroundImage, isTrue);
    expect(ext.backgroundAssetPath, 'assets/skins/phase-39/lunar-grooves.webp');
    expect(File(ext.backgroundAssetPath!).existsSync(), isTrue);
    expect(dark.scaffoldBackgroundColor, Colors.transparent);
    expect(dark.colorScheme.primary, const Color(0xFF68E4D5));
    expect(dark.colorScheme.surface, const Color(0xFF0D151B));
    expect(light.colorScheme.primary, const Color(0xFF005D58));
    expect(light.colorScheme.surface, const Color(0xFFF5FAF8));

    final lite = kBuiltInSkins.firstWhere((s) => s.id == 'phase-39-lite');
    final liteDark = AppTheme.buildDark(skin: lite);
    expect(liteDark.extension<AppSkinTheme>()!.hasBackgroundImage, isFalse);
    expect(liteDark.colorScheme.primary, const Color(0xFF68E4D5));
  });

  test('SkinNotifier imports, reloads with warning isolation, and deletes', () async {
    SharedPreferences.setMockInitialValues({});
    final tempRoot = await Directory.systemTemp.createTemp('mkz_skins_test');
    final importSrc = await Directory.systemTemp.createTemp('mkz_skin_src');
    addTearDown(() async {
      SkinNotifier.setSkinsDirectoryForTest(null);
      if (tempRoot.existsSync()) await tempRoot.delete(recursive: true);
      if (importSrc.existsSync()) await importSrc.delete(recursive: true);
    });

    SkinNotifier.setSkinsDirectoryForTest(tempRoot);
    await SkinNotifier.ensureInitialized();

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(skinProvider.notifier);

    final sampleFile = File(p.join(importSrc.path, 'ocean.json'));
    await sampleFile.writeAsString('''
{
  "schemaVersion": 1,
  "id": "ocean-breeze",
  "name": "海风蓝",
  "palette": { "seed": "#0284C7" },
  "shape": { "cardRadius": 20 }
}
''');

    final imported = await notifier.importSkinFile(sampleFile);
    expect(imported.ok, isTrue);
    expect(container.read(skinProvider).activeSkinId, 'ocean-breeze');

    // Drop a broken skin file and ensure reload records a warning without crashing
    await File(p.join(tempRoot.path, 'broken.json')).writeAsString('{ bad json');
    await notifier.reload();
    final stateAfterReload = container.read(skinProvider);
    expect(stateAfterReload.warnings.length, 1);
    expect(stateAfterReload.activeSkinId, 'ocean-breeze');

    // Built-in skins cannot be deleted
    expect(await notifier.deleteSkin('phase-39'), isFalse);
    expect(await notifier.deleteSkin('phase-39-lite'), isFalse);

    // Deleting active user skin falls back to default
    expect(await notifier.deleteSkin('ocean-breeze'), isTrue);
    expect(container.read(skinProvider).activeSkinId, kDefaultSkinId);
  });

  testWidgets('SkinSection renders without overflow on narrow screen and switches skin', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final tempRoot = Directory.systemTemp.createTempSync('mkz_skins_widget');
    addTearDown(() {
      SkinNotifier.setSkinsDirectoryForTest(null);
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });
    SkinNotifier.setSkinsDirectoryForTest(tempRoot);
    await tester.runAsync(() => SkinNotifier.ensureInitialized());

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(350, 640);
    addTearDown(tester.view.reset);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: SkinSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('皮肤中心'), findsOneWidget);
    expect(find.text('默认皮肤'), findsOneWidget);
    expect(find.text('月相 39'), findsOneWidget);
    expect(find.text('月相 39 · 纯色'), findsOneWidget);

    final beforeSize = tester.getSize(
      find.ancestor(of: find.text('月相 39'), matching: find.byType(InkWell)).first,
    );
    await tester.tap(find.text('月相 39'));
    await tester.pumpAndSettle();
    expect(container.read(skinProvider).activeSkinId, 'phase-39');

    final afterSize = tester.getSize(
      find.ancestor(of: find.text('月相 39'), matching: find.byType(InkWell)).first,
    );
    final defaultSize = tester.getSize(
      find.ancestor(of: find.text('默认皮肤'), matching: find.byType(InkWell)).first,
    );
    expect(afterSize, beforeSize);
    expect(afterSize.height, defaultSize.height);
  });
}
