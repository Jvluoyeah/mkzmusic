import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mikazsukis_playlist/common/app_update_service.dart';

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
    expect(asset.urls(DownloadSource.auto), [...mirrors, url]);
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
}
