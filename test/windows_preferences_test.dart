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

  test(
    'backup preserves liquid glass, motion, obs overlay and storage preferences',
    () async {
      await Future.wait([
        store.setValue('String', 'flutter.ui_bottom_bar_style', 'floating'),
        store.setValue('String', 'flutter.ui_liquid_glass_level', 'ultra'),
        store.setValue('Double', 'flutter.ui_liquid_glass_tint', 0.72),
        store.setValue('Bool', 'flutter.menuLyricsTranslation', false),
        store.setValue('Bool', 'flutter.keys.localEnabled', false),
        store.setValue('Bool', 'flutter.keys.enabled', true),
        store.setValue('Bool', 'flutter.netease_direct_bypass', true),
        store.setValue('String', 'flutter.ui_lyric_color_preset', 'vibrant_purple'),
        store.setValue('Int', 'flutter.ui_lyric_played_start', 0xFFEDE5FF),
        store.setValue('Int', 'flutter.ui_lyric_played_end', 0xFF9B72FF),
        store.setValue('Bool', 'flutter.ui_lyric_played_gradient', true),
        store.setValue('Int', 'flutter.ui_lyric_unplayed_start', 0xFFF9FAFF),
        store.setValue('Int', 'flutter.ui_lyric_unplayed_end', 0xFFD9DFF2),
        store.setValue('Bool', 'flutter.ui_lyric_unplayed_gradient', true),
        store.setValue('Bool', 'flutter.ui_lyric_gradient_vertical', true),
        store.setValue('String', 'flutter.motion_style', 'fluid'),
        store.setValue('Double', 'flutter.motion_speed_scale', 1.25),
        store.setValue('String', 'flutter.motion_reduce_mode', 'off'),
        store.setValue('Bool', 'flutter.motion_lyrics_transition', true),
        store.setValue('Bool', 'flutter.motion_gesture_physics', true),
        store.setValue('Bool', 'flutter.obs_overlay_enabled', true),
        store.setValue('Int', 'flutter.obs_overlay_port', 23339),
        store.setValue('String', 'flutter.obs_overlay_style', 'glass'),
        store.setValue('Double', 'flutter.obs_overlay_bg_opacity', 0.85),
        store.setValue('String', 'flutter.musicDownloadFolder', 'D:\\Music'),
        store.setValue('Int', 'flutter.imageCacheLimitMB', 100),
        store.setValue('Int', 'flutter.musicCacheDays', 7),
        store.setValue('String', 'flutter.musicFolder', 'E:\\LocalSongs'),
        store.setValue('Double', 'flutter.player_volume', 0.0),
        store.setValue('Double', 'flutter.player_volume_before_mute', 34.5),
        store.setValue('Bool', 'flutter.ui_taskbar_stacked_translation', true),
      ]);
      // Simulate corrupted primary file -> must recover from settings.backup.json
      config('Lunote').writeAsStringSync('{corrupt');
      final restored = await WindowsPreferences(root).getAll();
      expect(restored['flutter.ui_bottom_bar_style'], 'floating');
      expect(restored['flutter.ui_liquid_glass_level'], 'ultra');
      expect(restored['flutter.ui_liquid_glass_tint'], 0.72);
      expect(restored['flutter.menuLyricsTranslation'], false);
      expect(restored['flutter.keys.localEnabled'], false);
      expect(restored['flutter.keys.enabled'], true);
      expect(restored['flutter.netease_direct_bypass'], true);
      expect(restored['flutter.ui_lyric_color_preset'], 'vibrant_purple');
      expect(restored['flutter.ui_lyric_played_start'], 0xFFEDE5FF);
      expect(restored['flutter.ui_lyric_played_end'], 0xFF9B72FF);
      expect(restored['flutter.ui_lyric_played_gradient'], true);
      expect(restored['flutter.ui_lyric_unplayed_start'], 0xFFF9FAFF);
      expect(restored['flutter.ui_lyric_unplayed_end'], 0xFFD9DFF2);
      expect(restored['flutter.ui_lyric_unplayed_gradient'], true);
      expect(restored['flutter.ui_lyric_gradient_vertical'], true);
      expect(restored['flutter.motion_style'], 'fluid');
      expect(restored['flutter.motion_speed_scale'], 1.25);
      expect(restored['flutter.motion_reduce_mode'], 'off');
      expect(restored['flutter.motion_lyrics_transition'], true);
      expect(restored['flutter.motion_gesture_physics'], true);
      expect(restored['flutter.obs_overlay_enabled'], true);
      expect(restored['flutter.obs_overlay_port'], 23339);
      expect(restored['flutter.obs_overlay_style'], 'glass');
      expect(restored['flutter.obs_overlay_bg_opacity'], 0.85);
      expect(restored['flutter.musicDownloadFolder'], 'D:\\Music');
      expect(restored['flutter.imageCacheLimitMB'], 100);
      expect(restored['flutter.musicCacheDays'], 7);
      expect(restored['flutter.musicFolder'], 'E:\\LocalSongs');
      expect(restored['flutter.player_volume'], 0.0);
      expect(restored['flutter.player_volume_before_mute'], 34.5);
      expect(restored['flutter.ui_taskbar_stacked_translation'], true);
    },
  );
}
