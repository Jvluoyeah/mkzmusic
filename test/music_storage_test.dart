import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mikazsukis_playlist/common/music_storage.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'cleanup only removes eligible images inside app cache folders',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'lunote-storage-test-',
      );
      addTearDown(() => root.delete(recursive: true));
      final dir = await Directory('${root.path}/media_art').create();
      final old = await File('${dir.path}/old.jpg').writeAsBytes([1, 2]);
      await old.setLastModified(DateTime(2020));
      final recent = await File('${dir.path}/new.png').writeAsBytes([3]);
      final music = await File('${dir.path}/keep.flac').writeAsBytes([4]);
      final other = await File('${root.path}/keep.jpg').writeAsBytes([5]);
      expect(await MusicStorage.scan(root), 3);
      expect(await MusicStorage.scan(root, clearBefore: DateTime(2021)), 1);
      expect(await old.exists(), isFalse);
      expect(await recent.exists(), isTrue);
      expect(
        await MusicStorage.scan(
          root,
          clearBefore: DateTime.now().add(const Duration(seconds: 1)),
        ),
        0,
      );
      expect(await music.exists(), isTrue);
      expect(await other.exists(), isTrue);
    },
  );
  test(
    'menu lyrics inherit old preference once then stay independent',
    () async {
      SharedPreferences.setMockInitialValues({
        'ui_show_lyric_translation': false,
      });
      await AppearanceNotifier.ensureInitialized();
      final container = ProviderContainer.test();
      final notifier = container.read(appearanceProvider.notifier);
      await notifier.setShowLyricTranslation(true);
      expect(
        AppearanceNotifier.loadInitialState().menuLyricsTranslation,
        isFalse,
      );
      await notifier.setMenuLyricsTranslation(true);
      await notifier.setShowLyricTranslation(false);
      final restored = AppearanceNotifier.loadInitialState();
      expect(restored.showLyricTranslation, isFalse);
      expect(restored.menuLyricsTranslation, isTrue);
    },
  );
}
