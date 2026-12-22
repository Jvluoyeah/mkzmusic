import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/app_update_service.dart';
import 'package:mikazsukis_playlist/common/linux_update.dart';

void main() {
  AppReleaseInfo release(List<String> suffixes) => AppReleaseInfo(
    tagName: 'v2.0.0',
    version: '2.0.0',
    title: '',
    changelog: '',
    htmlUrl: '',
    publishedAt: null,
    assets: [
      for (final suffix in suffixes)
        AppReleaseAsset(
          name: 'MikazsukisPlaylist-linux-$suffix',
          downloadUrl: '',
          size: 100,
        ),
    ],
  );

  test('Linux updates stay in the installed format regardless of order', () {
    const formats = {
      LinuxPackage.deb: 'amd64.deb',
      LinuxPackage.rpm: 'x86_64.rpm',
      LinuxPackage.appImage: 'x86_64.AppImage',
    };
    for (final entry in formats.entries) {
      final others = formats.values.where((v) => v != entry.value).toList();
      AppReleaseAsset? select(List<String> names) =>
          release(names)
              .matchAssetForPlatform(isLinuxX64: true, linuxPackage: entry.key);
      expect(select([...others, entry.value])?.name, endsWith(entry.value));
      expect(select([...others, 'aarch64.rpm', 'aarch64.AppImage']), isNull);
    }
  });

  test(
    'unmarked bundles keep DEB and marked bundles use their own format',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      expect(LinuxPackage.detect(dir), LinuxPackage.deb);
      for (final format in [LinuxPackage.rpm, LinuxPackage.appImage]) {
        File('${dir.path}/linux-package').writeAsStringSync('${format.name}\n');
        expect(LinuxPackage.detect(dir), format);
      }
    },
  );

  test(
    'AppImage replacement preserves the old file on failed verification',
    () async {
      final dir = await Directory.systemTemp.createTemp('lunote test ');
      addTearDown(() => dir.delete(recursive: true));
      final old = File('${dir.path}/player.AppImage');
      final update = File('${dir.path}/new.AppImage');
      const header = [127, 69, 76, 70, 2, 1, 1, 0, 65, 73, 2];
      await old.writeAsBytes([...header, 1]);
      await update.writeAsBytes([...header, 2]);
      Future<bool> replace(bool valid) => replaceAppImage(
        update,
        old.path,
        (file) async => valid && (await file.readAsBytes()).last == 2,
      );
      final link = await Link('${dir.path}/linked.AppImage').create(old.path);
      expect(
        await replaceAppImage(update, link.path, (_) async => true),
        isFalse,
      );
      await link.delete();
      expect(await replace(false), isFalse);
      expect(await old.readAsBytes(), [...header, 1]);
      expect(await replace(true), isTrue);
      expect(await old.readAsBytes(), [...header, 2]);
      expect((await old.stat()).mode & 64, equals(64));
      await old.writeAsString('unrelated');
      expect(await replace(true), isFalse);
      expect(await old.readAsString(), 'unrelated');
      expect(dir.listSync(), hasLength(2));
    },
    skip: !Platform.isLinux,
  );
}
