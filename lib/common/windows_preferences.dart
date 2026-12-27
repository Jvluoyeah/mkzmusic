import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// Keep the original Windows JSON format so an older build can still read it.
class WindowsPreferences extends SharedPreferencesStorePlatform {
  WindowsPreferences(Directory vendor)
    : directory = Directory(p.join(vendor.path, 'Lunote'));

  static void install() {
    final roaming = Platform.environment['APPDATA'];
    if (roaming == null || roaming.isEmpty) return;
    SharedPreferencesStorePlatform.instance = WindowsPreferences(
      Directory(p.join(roaming, 'Mikazsuki')),
    );
  }

  final Directory directory;
  static const _fileName = 'shared_preferences.json';
  static const _marker = 'lunote.migrated.v1';
  File get _primary => File(p.join(directory.path, _fileName));
  File get _backup => File(p.join(directory.path, 'settings.backup.json'));

  // Only long-lived user preferences may cross profile directories or enter
  // the backup. Intentionally excluded keys:
  // - Credentials & session/device state: manual_cookie, api_enhanced_anon_cookie,
  //   api_enhanced_device_id, skin_store_manage_tokens.
  // - External backend override: api_enhanced_use_external, api_enhanced_base_url.
  // - Ephemeral / per-platform / history state: update_dismissed_version,
  //   android.systemLyrics, macos_native_audio_engine, search.history.*
  //   (account/device-local).
  static const _strings = {
    'api_enhanced_audio_level',
    'audio_cellular_quality',
    'player_repeat_mode',
    'ui_theme_mode',
    'ui_color_preset',
    'ui_scheme_style',
    'ui_style_preset',
    'ui_bottom_bar_style',
    'ui_liquid_glass_level',
    'ui_desktop_lyrics_mode',
    'ui_lyric_color_preset',
    'lyricFont',
    'update_download_source',
    'apple_player_options_v1',
    'library.order',
    'ui_active_skin_id',
    'motion_style',
    'motion_reduce_mode',
    'obs_overlay_style',
    'obs_overlay_text_align',
    'obs_overlay_bg_mode',
    'obs_overlay_accent_hex',
    'musicDownloadFolder',
    'musicFolder',
  };
  static const _flags = {
    'windowsTray',
    'ui_override_skin_colors',
    'ui_follow_cover_color',
    'ui_show_lyric_translation',
    'menuLyricsTranslation',
    'ui_desktop_lyrics_enabled',
    'ui_desktop_lyrics_locked',
    'ui_taskbar_stacked_translation',
    'ui_lyric_played_gradient',
    'ui_lyric_unplayed_gradient',
    'ui_lyric_gradient_vertical',
    'ui_player_edge_cover',
    'ui_apple_now_playing',
    'ui_show_hot_artists',
    'player_fade_enabled',
    'player_shuffle_enabled',
    'player_resume_last_session',
    'keys.localEnabled',
    'keys.enabled',
    'keys.media',
    'library.grid',
    'netease_scrobble_enabled',
    'netease_direct_bypass',
    'motion_lyrics_transition',
    'motion_gesture_physics',
    'obs_overlay_enabled',
    'obs_overlay_show_cover',
    'obs_overlay_show_translation',
    'obs_overlay_show_progress',
    'obs_overlay_hide_when_paused',
  };
  static const _integers = {
    'desktop_lyrics_taskbar_x',
    'lyrics_vertical_width_px',
    'lyrics_floating_height_px',
    'lyrics_vertical_height',
    'lyrics_floating_width',
    'lyrics_taskbar_width',
    'ui_taskbar_font_percent',
    'lyricOutline',
    'ui_lyric_played_start',
    'ui_lyric_played_end',
    'ui_lyric_unplayed_start',
    'ui_lyric_unplayed_end',
    'obs_overlay_port',
    'imageCacheLimitMB',
    'musicCacheDays',
  };
  static const _doubles = {
    'ui_desktop_lyrics_font_size',
    'lyrics_vertical_font_size',
    'ui_liquid_glass_tint',
    'motion_speed_scale',
    'obs_overlay_font_size',
    'obs_overlay_bg_opacity',
    'player_volume',
    'player_volume_before_mute',
  };

  static Map<String, dynamic> _settings(Map<String, dynamic> source) {
    final result = <String, dynamic>{};
    for (final entry in source.entries) {
      if (!entry.key.startsWith('flutter.')) continue;
      final name = entry.key.substring(8);
      final value = entry.value;
      if ((name == 'apple_font_order' &&
              value is List &&
              value.every((v) => v is String)) ||
          (_strings.contains(name) && value is String) ||
          ((_flags.contains(name) ||
                  name.startsWith('motion.') ||
                  name.startsWith('glow.')) &&
              value is bool) ||
          ((_integers.contains(name) ||
                  name.startsWith('keys.local.') ||
                  name.startsWith('keys.global.')) &&
              value is int)) {
        result[entry.key] = value;
      } else if (_doubles.contains(name) && value is num && value.isFinite) {
        result[entry.key] = value.toDouble();
      }
    }
    for (final mode in ['pos', 'vertical']) {
      final stem = 'flutter.desktop_lyrics_${mode}_';
      if (source['${stem}x'] is int && source['${stem}y'] is int) {
        result['${stem}x'] = source['${stem}x'];
        result['${stem}y'] = source['${stem}y'];
      }
    }
    return result;
  }

  static Map<String, dynamic>? _read(File file) {
    if (!file.existsSync()) return null;
    try {
      final data = jsonDecode(utf8.decode(file.readAsBytesSync()));
      return data is Map<String, dynamic> ? data : null;
    } on FormatException {
      return null;
    }
  }

  static Future<void> _replace(File file, Map<String, dynamic> data) async {
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(data), flush: true);
    await temp.rename(file.path);
  }

  // Serialize per-key mutations across installed, portable and debug copies.
  // Never write a whole stale in-memory cache back over a newer file.
  static Future<void> _tail = Future.value();
  Future<T> _run<T>(Future<T> Function() operation) {
    final work = _tail.then((_) async {
      directory.createSync(recursive: true);
      final lock = File(
        p.join(directory.path, 'settings.lock'),
      ).openSync(mode: FileMode.append);
      try {
        for (int attempt = 0; ; attempt++) {
          try {
            lock.lockSync(FileLock.exclusive, 0, 1);
            break;
          } on FileSystemException {
            if (attempt >= 30) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        }
        return await operation();
      } finally {
        lock.closeSync();
      }
    });
    _tail = work.then<void>((_) {}, onError: (Object _) {});
    return work;
  }

  static Future<void> flush() async {
    final store = SharedPreferencesStorePlatform.instance;
    if (store is WindowsPreferences) await _tail;
  }

  Future<Map<String, dynamic>> _load({bool startup = false}) async {
    final original = _read(_primary);
    final data = original ?? <String, dynamic>{};
    var repair = false;
    if (startup) {
      // A valid JSON object may still contain an obsolete preference type.
      final valid = _settings(data);
      for (final name in {
        ..._strings,
        ..._flags,
        ..._integers,
        ..._doubles,
        'apple_font_order',
      }) {
        final key = 'flutter.$name';
        if (!data.containsKey(key)) continue;
        if (!valid.containsKey(key)) {
          data.remove(key);
          repair = true;
        } else if (_doubles.contains(name) && data[key] is int) {
          data[key] = valid[key];
          repair = true;
        }
      }
      for (final mode in ['pos', 'vertical']) {
        final stem = 'flutter.desktop_lyrics_${mode}_';
        if ((data.containsKey('${stem}x') || data.containsKey('${stem}y')) &&
            !valid.containsKey('${stem}x')) {
          data.remove('${stem}x');
          data.remove('${stem}y');
          repair = true;
        }
      }
    }
    if (data[_marker] == true && !repair) return data;
    final backup = _read(_backup);
    if (backup != null) {
      _merge(data, backup);
    } else if (data[_marker] != true) {
      for (final name in ['月律 · Lunote', "Mikazsuki's Playlist"]) {
        final previous = _read(
          File(p.join(directory.parent.path, name, _fileName)),
        );
        if (previous != null) _merge(data, previous);
      }
    }
    data[_marker] = true;
    await _replace(_primary, data);
    return data;
  }

  static void _merge(Map<String, dynamic> data, Map<String, dynamic> source) {
    final settings = _settings(source);
    for (final mode in ['pos', 'vertical']) {
      final stem = 'flutter.desktop_lyrics_${mode}_';
      if (data.containsKey('${stem}x') || data.containsKey('${stem}y')) {
        settings.remove('${stem}x');
        settings.remove('${stem}y');
      }
    }
    settings.forEach((key, value) => data.putIfAbsent(key, () => value));
  }

  Future<void> _saveBackup(Map<String, dynamic> data) async {
    final settings = _settings(data);
    final old = _read(_backup);
    if (jsonEncode(old) != jsonEncode(settings)) {
      await _replace(_backup, settings);
    }
  }

  @override
  Future<Map<String, Object>> getAll() => _run(() async {
    final data = await _load(startup: true);
    try {
      await _saveBackup(data);
    } on FileSystemException {
      // A locked backup must not prevent loading the main preferences.
    }
    return <String, Object>{
      for (final e in data.entries)
        if (e.key.startsWith('flutter.') && e.value != null)
          e.key: e.value as Object,
    };
  });

  // Synchronous groups such as a position's X and Y share a single commit.
  final _pending = <void Function(Map<String, dynamic>)>[];
  Future<bool>? _commit;
  Future<bool> _update(void Function(Map<String, dynamic>) mutate) {
    _pending.add(mutate);
    return _commit ??= _writeBatch();
  }

  Future<bool> _writeBatch() async {
    var started = false;
    try {
      return await _run(() async {
        started = true;
        final batch = _pending.toList();
        _pending.clear();
        _commit = null;
        final data = await _load();
        final before = _settings(data);
        for (final mutate in batch) {
          mutate(data);
        }
        await _replace(_primary, data);
        if (!mapEquals(before, _settings(data))) await _saveBackup(data);
        return true;
      });
    } on FileSystemException {
      return false;
    } finally {
      if (!started) {
        _pending.clear();
        _commit = null;
      }
    }
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) =>
      _update((data) => data[key] = value);
  @override
  Future<bool> remove(String key) => _update((data) => data.remove(key));
  @override
  Future<bool> clear() =>
      _update((data) => data.removeWhere((k, _) => k.startsWith('flutter.')));
}
