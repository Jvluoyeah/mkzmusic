import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/skin_model.dart';
import 'package:mikazsukis_playlist/common/skin_service.dart';
import 'package:mikazsukis_playlist/common/skin_store_service.dart';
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

    // Built-in IDs like phase-39 / phase-39-lite must be rejected for external skins.
    for (final builtInId in ['phase-39', 'phase-39-lite']) {
      final res = parseSkinManifest({
        'schemaVersion': 1,
        'id': builtInId,
        'name': 'Shadow Built-In',
      });
      expect(res.isValid, isFalse);
    }
  });

  test('SkinNotifier deletes custom-named directories and .mkzskin.json files', () async {
    SharedPreferences.setMockInitialValues({});
    final tempRoot = await Directory.systemTemp.createTemp('mkz_skins_del');
    addTearDown(() async {
      SkinNotifier.setSkinsDirectoryForTest(null);
      if (tempRoot.existsSync()) await tempRoot.delete(recursive: true);
    });

    final customFolder = Directory(p.join(tempRoot.path, 'my_folder_name'));
    await customFolder.create(recursive: true);
    await File(p.join(customFolder.path, 'skin.json')).writeAsString('''
{
  "schemaVersion": 1,
  "id": "custom-dir-skin",
  "name": "自定义目录皮肤"
}
''');
    final mkzJson = File(p.join(tempRoot.path, 'loose.mkzskin.json'));
    await mkzJson.writeAsString('''
{
  "schemaVersion": 1,
  "id": "loose-file-skin",
  "name": "单文件皮肤"
}
''');

    SkinNotifier.setSkinsDirectoryForTest(tempRoot);
    await SkinNotifier.ensureInitialized();

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(skinProvider.notifier);

    expect(
      container.read(skinProvider).skins.any((s) => s.id == 'custom-dir-skin'),
      isTrue,
    );
    expect(
      container.read(skinProvider).skins.any((s) => s.id == 'loose-file-skin'),
      isTrue,
    );

    expect(await notifier.deleteSkin('custom-dir-skin'), isTrue);
    expect(customFolder.existsSync(), isFalse);
    expect(await notifier.deleteSkin('loose-file-skin'), isTrue);
    expect(mkzJson.existsSync(), isFalse);
    expect(await notifier.deleteSkin('non-existent'), isFalse);

    // Re-importing a skin replaces any shadowing loose .json file and handles
    // deleting a ghost entry whose files were removed externally.
    final looseShadow = File(p.join(tempRoot.path, 'aaa_shadow.json'));
    await looseShadow.writeAsString(
      '{"schemaVersion":1,"id":"reimport-skin","name":"Old Name"}',
    );
    await notifier.reload();
    expect(
      container
          .read(skinProvider)
          .skins
          .firstWhere((s) => s.id == 'reimport-skin')
          .name,
      'Old Name',
    );

    final updatedSrc = File(p.join(tempRoot.path, '_src_updated.json'));
    await updatedSrc.writeAsString(
      '{"schemaVersion":1,"id":"reimport-skin","name":"New Name"}',
    );
    final reimported = await notifier.importSkinFile(updatedSrc);
    expect(reimported.ok, isTrue);
    expect(looseShadow.existsSync(), isFalse);
    expect(
      container
          .read(skinProvider)
          .skins
          .firstWhere((s) => s.id == 'reimport-skin')
          .name,
      'New Name',
    );

    // Externally deleting the directory and calling deleteSkin clears ghost state.
    await Directory(p.join(tempRoot.path, 'reimport-skin'))
        .delete(recursive: true);
    expect(await notifier.deleteSkin('reimport-skin'), isTrue);
    expect(
      container.read(skinProvider).skins.any((s) => s.id == 'reimport-skin'),
      isFalse,
    );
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

  test('SkinStoreService fetches catalog, downloads, and uploads over HTTP', () async {
    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = prevOverrides);

    SharedPreferences.setMockInitialValues({});
    final tempRoot = await Directory.systemTemp.createTemp('mkz_store_test');
    addTearDown(() async {
      SkinNotifier.setSkinsDirectoryForTest(null);
      if (tempRoot.existsSync()) await tempRoot.delete(recursive: true);
    });
    SkinNotifier.setSkinsDirectoryForTest(tempRoot);
    await SkinNotifier.ensureInitialized();

    final uploaded = <String, Map<String, dynamic>>{};
    var downloadHits = 0;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    server.listen((req) async {
      final path = req.uri.path;
      if (req.method == 'GET' && path == '/api/skins') {
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode({
            'skins': [
              {
                'id': 'cloud-sakura',
                'name': '云端樱花',
                'version': '1.0.0',
                'author': 'Tester',
                'description': '线上商店测试皮肤',
                'swatches': {
                  'light': ['#EC4899', '#F9A8D4', '#FFF5F8'],
                  'dark': ['#F472B6', '#831843', '#191115'],
                },
                'hasBackground': false,
                'manifestUrl': '/api/skins/cloud-sakura/manifest',
                'downloads': downloadHits,
                'uploadedAt': '2026-12-16T00:00:00Z',
              },
            ],
          }),
        );
      } else if (req.method == 'GET' &&
          path == '/api/skins/cloud-sakura/manifest') {
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode({
            'schemaVersion': 1,
            'id': 'cloud-sakura',
            'name': '云端樱花',
            'version': '1.0.0',
            'author': 'Tester',
            'palette': {'seed': '#EC4899'},
          }),
        );
      } else if (req.method == 'POST' &&
          path == '/api/skins/cloud-sakura/download') {
        downloadHits++;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'ok': true, 'downloads': downloadHits}));
      } else if (req.method == 'POST' && path == '/api/skins') {
        final raw = await utf8.decoder.bind(req).join();
        final body = jsonDecode(raw) as Map<String, dynamic>;
        final m = body['manifest'] as Map<String, dynamic>;
        uploaded[m['id'] as String] = m;
        req.response.statusCode = 201;
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode({
            'ok': true,
            'skin': {
              'id': m['id'],
              'name': m['name'],
              'version': m['version'],
              'author': m['author'],
              'description': m['description'] ?? '',
              'swatches': {'light': [], 'dark': []},
              'hasBackground': false,
              'manifestUrl': '/api/skins/${m['id']}/manifest',
              'downloads': 0,
              'uploadedAt': '2026-12-16T00:00:00Z',
            },
          }),
        );
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    final store = SkinStoreService(
      baseUrls: ['http://127.0.0.1:${server.port}'],
    );
    final catalog = await store.fetchCatalog();
    expect(catalog.error, isNull);
    expect(catalog.items.length, 1);
    expect(catalog.items.first.id, 'cloud-sakura');

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(skinProvider.notifier);

    final installed = await store.downloadAndInstall(
      catalog.items.first,
      notifier,
    );
    expect(installed.ok, isTrue);
    expect(container.read(skinProvider).activeSkinId, 'cloud-sakura');
    expect(downloadHits, 1);

    final uploadRes = await store.uploadSkin(installed.skin!);
    expect(uploadRes.ok, isTrue);
    expect(uploaded.containsKey('cloud-sakura'), isTrue);
  });

  test('SkinNotifier imports nested .zip skin package with background image', () async {
    SharedPreferences.setMockInitialValues({});
    final tempRoot = await Directory.systemTemp.createTemp('mkz_zip_skins');
    final zipDir = await Directory.systemTemp.createTemp('mkz_zip_src');
    addTearDown(() async {
      SkinNotifier.setSkinsDirectoryForTest(null);
      if (tempRoot.existsSync()) await tempRoot.delete(recursive: true);
      if (zipDir.existsSync()) await zipDir.delete(recursive: true);
    });
    SkinNotifier.setSkinsDirectoryForTest(tempRoot);
    await SkinNotifier.ensureInitialized();

    final archive = Archive();
    final manifestBytes = utf8.encode('''
{
  "schemaVersion": 1,
  "id": "zip-night",
  "name": "压缩包夜色",
  "palette": { "seed": "#6366F1" },
  "surface": { "backgroundImage": "assets/bg.png", "backgroundOpacity": 0.25 }
}
''');
    // Minimal PNG header bytes
    final pngBytes = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0];
    archive.addFile(ArchiveFile('zip-night/skin.json', manifestBytes.length, manifestBytes));
    archive.addFile(ArchiveFile('zip-night/assets/bg.png', pngBytes.length, pngBytes));

    final zipFile = File(p.join(zipDir.path, 'zip-night.zip'));
    await zipFile.writeAsBytes(ZipEncoder().encode(archive));

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final res = await container.read(skinProvider.notifier).importSkinZip(zipFile);
    expect(res.ok, isTrue, reason: res.error);
    expect(res.skin!.id, 'zip-night');
    expect(res.skin!.resolveBackgroundFile()?.existsSync(), isTrue);
  });

  test('SkinStoreService supports owner update, delete, and version compare', () async {
    expect(isNewerSkinVersion('1.1.0', '1.0.9'), isTrue);
    expect(isNewerSkinVersion('1.0.0', '1.0.0'), isFalse);
    expect(isNewerSkinVersion('0.9.5', '1.0.0'), isFalse);

    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = prevOverrides);
    SharedPreferences.setMockInitialValues({});

    var storedVersion = '1.0.0';
    var deleted = false;
    const issuedToken = 'test-owner-secret-token';

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    server.listen((req) async {
      final path = req.uri.path;
      final token = req.headers.value('x-manage-token');
      if (req.method == 'POST' && path == '/api/skins') {
        final raw = await utf8.decoder.bind(req).join();
        final m = (jsonDecode(raw) as Map)['manifest'] as Map;
        req.response.statusCode = 201;
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode({
            'ok': true,
            'manageToken': issuedToken,
            'skin': {
              'id': m['id'],
              'name': m['name'],
              'version': m['version'],
              'author': m['author'],
              'description': '',
              'swatches': {'light': [], 'dark': []},
              'hasBackground': false,
              'manifestUrl': '/api/skins/${m['id']}/manifest',
              'downloads': 0,
              'uploadedAt': '2026-12-16T00:00:00Z',
            },
          }),
        );
      } else if (req.method == 'PUT' && path == '/api/skins/my-cloud-skin') {
        if (token != issuedToken) {
          req.response.statusCode = 403;
          req.response.write(jsonEncode({'error': 'forbidden'}));
        } else {
          final raw = await utf8.decoder.bind(req).join();
          final m = (jsonDecode(raw) as Map)['manifest'] as Map;
          storedVersion = m['version'] as String;
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType.json;
          req.response.write(
            jsonEncode({
              'ok': true,
              'skin': {
                'id': 'my-cloud-skin',
                'name': m['name'],
                'version': storedVersion,
                'author': m['author'],
                'description': '',
                'swatches': {'light': [], 'dark': []},
                'hasBackground': false,
                'manifestUrl': '/api/skins/my-cloud-skin/manifest',
                'downloads': 3,
                'uploadedAt': '2026-12-16T00:00:00Z',
              },
            }),
          );
        }
      } else if (req.method == 'DELETE' && path == '/api/skins/my-cloud-skin') {
        if (token != issuedToken) {
          req.response.statusCode = 403;
          req.response.write(jsonEncode({'error': 'forbidden'}));
        } else {
          deleted = true;
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({'ok': true, 'deleted': 'my-cloud-skin'}));
        }
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    final store = SkinStoreService(
      baseUrls: ['http://127.0.0.1:${server.port}'],
    );
    const v1 = PlayerSkin(
      id: 'my-cloud-skin',
      name: '自制云皮肤',
      version: '1.0.0',
      author: 'Me',
    );
    final up = await store.uploadSkin(v1);
    expect(up.ok, isTrue);
    expect((await store.ownedSkinIds()).contains('my-cloud-skin'), isTrue);

    const v2 = PlayerSkin(
      id: 'my-cloud-skin',
      name: '自制云皮肤',
      version: '1.2.0',
      author: 'Me',
    );
    final upd = await store.uploadSkin(v2);
    expect(upd.ok, isTrue);
    expect(upd.updated, isTrue);
    expect(storedVersion, '1.2.0');

    final del = await store.deleteRemoteSkin('my-cloud-skin');
    expect(del.ok, isTrue);
    expect(deleted, isTrue);
    expect((await store.ownedSkinIds()).contains('my-cloud-skin'), isFalse);
  });
}
