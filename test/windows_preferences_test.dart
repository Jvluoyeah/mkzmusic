import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/windows_preferences.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

void main() {
  late Directory root;
  late WindowsPreferences store;
  File config(String name) =>
      File(p.join(root.path, name, 'shared_preferences.json'));
  void seed(String name, Map<String, Object> values) {
    final f = config(name);
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(jsonEncode(values));
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('lunote-settings-test-');
    store = WindowsPreferences(root);
  });
  tearDown(() => root.deleteSync(recursive: true));

  test(
    'newest available preferences win and removed shortcuts stay removed',
    () async {
      seed("Mikazsuki's Playlist", {
        'flutter.ui_desktop_lyrics_font_size': 34,
        'flutter.desktop_lyrics_pos_x': -100,
        'flutter.desktop_lyrics_pos_y': 220,
        'flutter.keys.local.play': 42,
        'flutter.desktop_lyrics_taskbar_x': 55,
        'flutter.api_enhanced_audio_level': 'exhigh',
        'flutter.unrelated': 'excluded',
      });
      seed('月律 · Lunote', {
        'flutter.desktop_lyrics_taskbar_x': 99,
        'flutter.windowsTray': true,
        'flutter.desktop_lyrics_pos_x': 80,
      });
      seed('Lunote', {
        'flutter.windowsTray': false,
        'flutter.api_enhanced_audio_level': 'jymaster',
        'flutter.unmanaged': 'current',
      });
      final values = await store.getAll();
      expect(values['flutter.windowsTray'], false);
      expect(values['flutter.api_enhanced_audio_level'], 'jymaster');
      expect(values['flutter.desktop_lyrics_pos_x'], -100);
      expect(values['flutter.desktop_lyrics_pos_y'], 220);
      expect(values['flutter.desktop_lyrics_taskbar_x'], 99);
      expect(values['flutter.ui_desktop_lyrics_font_size'], isA<double>());
      expect(values['flutter.unmanaged'], 'current');
      expect(values.containsKey('flutter.unrelated'), false);
      expect(values['flutter.keys.local.play'], 42);
      await store.remove('flutter.keys.local.play');
      expect(
        (await WindowsPreferences(
          root,
        ).getAll()).containsKey('flutter.keys.local.play'),
        false,
      );
    },
  );

  test('truncation recovers settings without restoring private data', () async {
    await Future.wait([
      store.setValue('String', 'flutter.api_enhanced_audio_level', 'lossless'),
      store.setValue('String', 'flutter.unmanaged', 'private'),
      store.setValue('Int', 'flutter.desktop_lyrics_vertical_x', 10),
      store.setValue('Int', 'flutter.desktop_lyrics_vertical_y', 20),
    ]);
    final backup = File(p.join(store.directory.path, 'settings.backup.json'));
    expect(backup.readAsStringSync(), isNot(contains('private')));
    config('Lunote').writeAsStringSync('{"');
    final restored = await WindowsPreferences(root).getAll();
    expect(restored['flutter.api_enhanced_audio_level'], 'lossless');
    expect(restored['flutter.desktop_lyrics_vertical_y'], 20);
    expect(restored.containsKey('flutter.unmanaged'), false);
    await store.clear();
    expect(await WindowsPreferences(root).getAll(), isEmpty);
  });

  test(
    'separate instances merge updates without losing other settings',
    () async {
      final other = WindowsPreferences(root);
      await Future.wait([store.getAll(), other.getAll()]);
      await Future.wait([
        store.setValue('Int', 'flutter.lyrics_taskbar_width', 25),
        other.setValue('Bool', 'flutter.windowsTray', true),
      ]);
      expect(await store.getAll(), {
        'flutter.lyrics_taskbar_width': 25,
        'flutter.windowsTray': true,
      });
    },
  );

  test(
    'wrong types and incomplete coordinates are repaired as a pair',
    () async {
      await Future.wait([
        store.setValue('Int', 'flutter.desktop_lyrics_pos_x', -60),
        store.setValue('Int', 'flutter.desktop_lyrics_pos_y', 100),
        store.setValue('Bool', 'flutter.windowsTray', true),
      ]);
      final file = config('Lunote');
      final data = jsonDecode(file.readAsStringSync()) as Map;
      data.remove('flutter.desktop_lyrics_pos_y');
      data['flutter.desktop_lyrics_pos_x'] = 777;
      data['flutter.windowsTray'] = 'incorrect';
      data['flutter.player_volume'] = 42;
      file.writeAsStringSync(jsonEncode(data));
      final restored = await store.getAll();
      expect(restored['flutter.desktop_lyrics_pos_x'], -60);
      expect(restored['flutter.desktop_lyrics_pos_y'], 100);
      expect(restored['flutter.windowsTray'], true);
      expect(restored['flutter.player_volume'], isA<double>());
    },
  );

  test('legacy preferences API survives a cold start', () async {
    final previous = SharedPreferencesStorePlatform.instance;
    addTearDown(() {
      SharedPreferences.resetStatic();
      SharedPreferencesStorePlatform.instance = previous;
    });
    SharedPreferences.resetStatic();
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('list', ['one', 'two']);
    await prefs.setDouble('player_volume', 35.5);
    await WindowsPreferences.flush();
    SharedPreferences.resetStatic();
    SharedPreferencesStorePlatform.instance = WindowsPreferences(root);
    final loaded = await SharedPreferences.getInstance();
    expect(loaded.getDouble('player_volume'), 35.5);
    expect(loaded.getStringList('list'), ['one', 'two']);
  });
}
