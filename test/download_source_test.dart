import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/app_update_service.dart';
import 'package:mikazsukis_playlist/common/update_mirror_speed.dart';
import 'package:mikazsukis_playlist/widgets/update_dialog.dart';

void main() {
  const url =
      'https://github.com/Jvluoyeah/mkzmusic/releases/download/v1.1.10/player-windows.exe';
  const asset = AppReleaseAsset(
    name: 'player-windows.exe',
    downloadUrl: url,
    size: 3,
    digest:
        'sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
  );
  test('explicit choices never cross over', () {
    final mirrors = asset.urls(DownloadSource.mirror);
    expect(mirrors, [
      'https://music.mikazsuki.top/gh-dl/v1.1.10/player-windows.exe',
      'https://mikazsuki.top/music/gh-dl/v1.1.10/player-windows.exe',
    ]);
    expect(asset.urls(DownloadSource.github), [url]);
    expect(asset.urls(DownloadSource.backup), [mirrors.last]);
    const proxy = 'https://gh-proxy.org/$url';
    expect(asset.urls(DownloadSource.ghProxy), [proxy]);
    const second = 'https://gh-proxy.com/$url';
    expect(asset.urls(DownloadSource.ghProxyCom), [second]);
    expect(asset.urls(DownloadSource.auto), [...mirrors, proxy, second, url]);
  });
  test(
    'fastest first, failed mirrors last and stable fallback order',
    () async {
      var calls = 0;
      final tester = UpdateMirrorSpeed(
        measure: (url, size) async {
          calls++;
          return url == 'fast' ? 300.0 : 0.0;
        },
      );
      const urls = ['a', 'fast', 'b'];
      final first = tester.test(urls, 3);
      expect(tester.test(urls, 3), same(first));
      expect(UpdateMirrorSpeed.ranked(await first), ['fast', 'a', 'b']);
      await tester.test(urls, 3);
      expect(calls, 3);
      await tester.test(urls, 3, refresh: true);
      expect(calls, 6);
      await tester.test(urls, 4);
      expect(calls, 9);
    },
  );
  test('proxy choice persists and never forwards foreign links', () async {
    SharedPreferences.setMockInitialValues({});
    await DownloadSource.ghProxy.save();
    expect(await DownloadSource.load(), DownloadSource.ghProxy);
    final foreign = AppReleaseAsset(
      name: asset.name,
      downloadUrl: url.replaceFirst('github.com', 'example.org'),
      size: asset.size,
      digest: asset.digest,
    );
    expect(foreign.urls(DownloadSource.ghProxy), isEmpty);
    const unsigned = AppReleaseAsset(
      name: 'player-windows.exe',
      downloadUrl: url,
      size: 3,
    );
    expect(unsigned.urls(DownloadSource.ghProxy), isEmpty);
    expect(unsigned.urls(DownloadSource.auto), [
      ...unsigned.urls(DownloadSource.mirror),
      url,
    ]);
  });
  test('reject truncated or changed packages', () async {
    final dir = await Directory.systemTemp.createTemp('update_test');
    final f = File('${dir.path}/payload');
    addTearDown(() async {
      await f.delete();
      await dir.delete();
    });
    for (final text in ['abc', 'ab', 'abd']) {
      await f.writeAsString(text);
      expect(await asset.verify(f), text == 'abc');
    }
  });
  testWidgets('choose GitHub on a small screen and remember it', (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 568);
    addTearDown(t.view.reset);
    expect(await DownloadSource.load(), DownloadSource.auto);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showUpdateDialog(
                ctx,
                const AppReleaseInfo(
                  tagName: 'v2.0.0',
                  version: '2.0.0',
                  title: '',
                  changelog: '更新',
                  htmlUrl: '',
                  publishedAt: null,
                  assets: [
                    asset,
                    AppReleaseAsset(
                      name: 'MikazsukisPlaylist-linux-amd64.deb',
                      downloadUrl: '',
                      size: 3,
                    ),
                  ],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('自动选择'));
    await t.pumpAndSettle();
    await t.tap(find.text('仅 GitHub 原版').last);
    await t.pumpAndSettle();
    expect(await DownloadSource.load(), DownloadSource.github);
    expect(find.text(DownloadSource.github.description), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  test('Linux x64 prefers linux-amd64.deb and falls back to legacy amd64.deb', () {
    const legacy = AppReleaseAsset(
      name: 'MikazsukisPlaylist-kubuntu-24.04-amd64.deb',
      downloadUrl:
          'https://github.com/Jvluoyeah/mkzmusic/releases/download/v1.1.15/MikazsukisPlaylist-kubuntu-24.04-amd64.deb',
      size: 100,
    );
    const modern = AppReleaseAsset(
      name: 'MikazsukisPlaylist-linux-amd64.deb',
      downloadUrl:
          'https://github.com/Jvluoyeah/mkzmusic/releases/download/v1.1.16/MikazsukisPlaylist-linux-amd64.deb',
      size: 100,
    );
    final both = AppReleaseInfo(
      tagName: 'v1.1.16',
      version: '1.1.16',
      title: '',
      changelog: '',
      htmlUrl: '',
      publishedAt: null,
      assets: const [legacy, modern],
    );
    expect(both.matchAssetForPlatform(isLinuxX64: true), modern);

    final onlyLegacy = AppReleaseInfo(
      tagName: 'v1.1.15',
      version: '1.1.15',
      title: '',
      changelog: '',
      htmlUrl: '',
      publishedAt: null,
      assets: const [legacy],
    );
    expect(onlyLegacy.matchAssetForPlatform(isLinuxX64: true), legacy);
  });

  test('force-update directive targets versions <= ceiling and strips comments', () {
    const release = AppReleaseInfo(
      tagName: 'v1.2.1',
      version: '1.2.1',
      title: 'v1.2.1',
      changelog: '<!-- force-update-from: 1.2.0 -->\n# 修复版\n内容正文',
      htmlUrl: '',
      publishedAt: null,
      assets: [],
    );
    expect(release.requiresForceUpdateFor('1.2.0'), isTrue);
    expect(release.requiresForceUpdateFor('1.1.35'), isTrue);
    expect(release.requiresForceUpdateFor('1.2.1'), isFalse);
    expect(release.displayChangelog, '# 修复版\n内容正文');

    // Two-part ceiling version (1.2) must match equivalent three-part local (1.2.0).
    const shortCeiling = AppReleaseInfo(
      tagName: 'v1.2.1',
      version: '1.2.1',
      title: 'v1.2.1',
      changelog: '<!-- force-update-from: 1.2 -->\nFix',
      htmlUrl: '',
      publishedAt: null,
      assets: [],
    );
    expect(shortCeiling.requiresForceUpdateFor('1.2.0'), isTrue);
    expect(shortCeiling.requiresForceUpdateFor('1.2.1'), isFalse);

    // Embedded GitHub quick-download badge table is stripped from in-app notes.
    const withMenu = AppReleaseInfo(
      tagName: 'v1.3.9',
      version: '1.3.9',
      title: 'v1.3.9',
      changelog:
          '<!-- force-update -->\n# 月律 v1.3.9\n更新正文\n\n<!-- lunote-download-menu-start -->\n### Download based on your OS:\n| OS | Download |\n<!-- lunote-download-menu-end -->',
      htmlUrl: '',
      publishedAt: null,
      assets: [],
    );
    expect(withMenu.requiresForceUpdateFor('1.3.8'), isTrue);
    expect(withMenu.displayChangelog, '# 月律 v1.3.9\n更新正文');
  });

  test('Windows platform matching respects installer vs portable preference and BOM update script', () {
    const zip = AppReleaseAsset(
      name: 'MikazsukisPlaylist-windows-x64.zip',
      downloadUrl: '',
      size: 100,
    );
    const exe = AppReleaseAsset(
      name: 'MikazsukisPlaylist-windows-x64-Setup.exe',
      downloadUrl: '',
      size: 100,
    );
    const release = AppReleaseInfo(
      tagName: 'v1.3.2',
      version: '1.3.2',
      title: 'v1.3.2',
      changelog: '',
      htmlUrl: '',
      publishedAt: null,
      assets: [zip, exe],
    );
    expect(
      release.matchAssetForPlatform(
        isWindows: true,
        preferWindowsInstaller: false,
      ),
      zip,
    );
    expect(
      release.matchAssetForPlatform(
        isWindows: true,
        preferWindowsInstaller: true,
      ),
      exe,
    );

    final script = AppUpdateService.buildWindowsZipUpdateScript(
      processId: 4242,
      zipPath: r"C:\Users\中文'名\Downloads\update.zip",
      appDir: r'C:\Users\中文\App',
      exePath: r'C:\Users\中文\App\MikazsukisPlaylist.exe',
    );
    expect(script.startsWith('\uFEFF'), isTrue);
    expect(script, contains("C:\\Users\\中文''名\\Downloads\\update.zip"));
    expect(script, contains('finally'));
    expect(script, contains(r'Remove-Item -LiteralPath $PSCommandPath'));
  });

  test('Android APK matching selects exact device ABI and falls back to universal safely', () {
    const universal = AppReleaseAsset(
      name: 'MikazsukisPlaylist-android.apk',
      downloadUrl: 'https://github.com/Jvluoyeah/mkzmusic/releases/download/v1.3.10/MikazsukisPlaylist-android.apk',
      size: 120000000,
    );
    const arm64 = AppReleaseAsset(
      name: 'MikazsukisPlaylist-android_arm64-v8a.apk',
      downloadUrl: 'https://github.com/Jvluoyeah/mkzmusic/releases/download/v1.3.10/MikazsukisPlaylist-android_arm64-v8a.apk',
      size: 42000000,
    );
    const armv7 = AppReleaseAsset(
      name: 'MikazsukisPlaylist-android_armeabi-v7a.apk',
      downloadUrl: 'https://github.com/Jvluoyeah/mkzmusic/releases/download/v1.3.10/MikazsukisPlaylist-android_armeabi-v7a.apk',
      size: 38000000,
    );
    const x86_64 = AppReleaseAsset(
      name: 'MikazsukisPlaylist-android_x86_64.apk',
      downloadUrl: 'https://github.com/Jvluoyeah/mkzmusic/releases/download/v1.3.10/MikazsukisPlaylist-android_x86_64.apk',
      size: 45000000,
    );

    // GitHub API sorts assets alphabetically: universal ('.' = 46) MUST sort
    // before split APKs ('_' = 95) so legacy clients (<= 1.3.9) stay safe.
    final sortedNames = [arm64.name, armv7.name, x86_64.name, universal.name]
      ..sort();
    expect(sortedNames.first, universal.name);

    const splitRelease = AppReleaseInfo(
      tagName: 'v1.3.10',
      version: '1.3.10',
      title: 'v1.3.10',
      changelog: '',
      htmlUrl: '',
      publishedAt: null,
      assets: [universal, arm64, armv7, x86_64],
    );

    expect(
      splitRelease.matchAssetForPlatform(
        isAndroid: true,
        androidAbis: const ['arm64-v8a', 'armeabi-v7a'],
      ),
      arm64,
    );
    expect(
      splitRelease.matchAssetForPlatform(
        isAndroid: true,
        androidAbis: const ['armeabi-v7a', 'armeabi'],
      ),
      armv7,
    );
    expect(
      splitRelease.matchAssetForPlatform(
        isAndroid: true,
        androidAbis: const ['x86_64', 'x86'],
      ),
      x86_64,
    );
    // 32-bit x86 or unknown/empty ABI falls back safely to Universal APK.
    expect(
      splitRelease.matchAssetForPlatform(
        isAndroid: true,
        androidAbis: const ['x86'],
      ),
      universal,
    );
    expect(
      splitRelease.matchAssetForPlatform(
        isAndroid: true,
        androidAbis: const [],
      ),
      universal,
    );

    // Older release with only universal APK still matches on arm64 devices.
    const legacyRelease = AppReleaseInfo(
      tagName: 'v1.3.9',
      version: '1.3.9',
      title: 'v1.3.9',
      changelog: '',
      htmlUrl: '',
      publishedAt: null,
      assets: [universal],
    );
    expect(
      legacyRelease.matchAssetForPlatform(
        isAndroid: true,
        androidAbis: const ['arm64-v8a', 'armeabi-v7a'],
      ),
      universal,
    );

    // Dart VM Platform.version fallback inference.
    expect(
      AppUpdateService.inferAndroidAbisFromPlatformVersion(
        '3.10.0 (stable) on "android_arm64"',
      ),
      const ['arm64-v8a', 'armeabi-v7a'],
    );
    expect(
      AppUpdateService.inferAndroidAbisFromPlatformVersion(
        '3.10.0 (stable) on "android_arm"',
      ),
      const ['armeabi-v7a'],
    );
    expect(
      AppUpdateService.inferAndroidAbisFromPlatformVersion(
        '3.10.0 (stable) on "android_x64"',
      ),
      const ['x86_64'],
    );
  });
}
