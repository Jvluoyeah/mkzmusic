import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'platform_channels.dart';

bool get desktopPlayer =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;

bool get globalHotkeysSupported => Platform.isWindows || Platform.isMacOS;

bool get mediaKeysSupported => Platform.isWindows;

enum ShortcutScope {
  inApp('程序内快捷键', '仅在月律窗口处于前台（且未在输入框输入）时生效'),
  global('全局快捷键', '月律处于后台或最小化时也能触发，需包含修饰键组合');

  const ShortcutScope(this.label, this.description);
  final String label;
  final String description;
  bool get isGlobal => this == ShortcutScope.global;
}

enum PlayerAction {
  play('播放 / 暂停', 80),
  previous('上一首', 37),
  next('下一首', 39),
  louder('音量加', 38),
  softer('音量减', 40),
  mini('迷你 / 完整模式', 77),
  like('喜欢歌曲', 76),
  lyrics('桌面歌词', 68),
  translate('歌词翻译', 84),
  screen('全屏播放器', 70);

  const PlayerAction(this.label, this.code);
  final String label;
  final int code;
  bool get supported =>
      this != lyrics ||
      Platform.isWindows ||
      Platform.isLinux ||
      Platform.isMacOS;
}

enum PlayerGlow {
  progress('进度条流光'),
  lyric('当前歌词柔光'),
  cover('专辑封面光晕');

  const PlayerGlow(this.label);
  final String label;
}

enum LyricEffect {
  fade('缓慢浮现'),
  rise('轻轻上浮'),
  zoom('当前行放大');

  const LyricEffect(this.label);
  final String label;
}

// Win32 virtual key in the low byte, modifier flags in the next byte.
const _names = {32: 'Space', 37: 'Left', 38: 'Up', 39: 'Right', 40: 'Down'};
const _arrows = [
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.arrowDown,
];
int? playerChord(
  LogicalKeyboardKey key, {
  required bool ctrl,
  required bool alt,
  required bool shift,
  required bool meta,
}) {
  int vk;
  if (_arrows.contains(key)) {
    vk = 37 + _arrows.indexOf(key);
  } else if (key == LogicalKeyboardKey.space) {
    vk = 32;
  } else if (key.keyId >= LogicalKeyboardKey.f1.keyId &&
      key.keyId <= LogicalKeyboardKey.f12.keyId) {
    vk = 112 + key.keyId - LogicalKeyboardKey.f1.keyId;
  } else if (RegExp(r'^[A-Za-z0-9]$').hasMatch(key.keyLabel)) {
    vk = key.keyLabel.toUpperCase().codeUnitAt(0);
  } else {
    return null;
  }
  if (!ctrl && !alt && !meta && vk < 112 && vk != 32) return null;
  if (alt && vk == 115) return null;
  return vk |
      (alt ? 256 : 0) |
      (ctrl ? 512 : 0) |
      (shift ? 1024 : 0) |
      (meta ? 2048 : 0);
}

int? currentChord(KeyEvent event) {
  final k = HardwareKeyboard.instance;
  return playerChord(
    event.logicalKey,
    ctrl: k.isControlPressed,
    alt: k.isAltPressed,
    shift: k.isShiftPressed,
    meta: k.isMetaPressed,
  );
}

String chordLabel(int value) {
  if (value == 0) return '未绑定';
  final vk = value & 255;
  return [
    if (value & 512 != 0) 'Ctrl',
    if (value & 256 != 0) 'Alt',
    if (value & 1024 != 0) 'Shift',
    if (value & 2048 != 0) Platform.isMacOS ? '⌘' : 'Win',
    _names[vk] ?? (vk >= 112 ? 'F${vk - 111}' : String.fromCharCode(vk)),
  ].join(' + ');
}

final playerKeys = PlayerKeys();

class PlayerKeys extends ChangeNotifier {
  static const channel = PlayerKeysChannel.channel;
  late SharedPreferences prefs;
  final bindings = <String, int>{};
  final lights = <PlayerGlow>{};
  final effects = <LyricEffect>{};
  Set<String> occupied = {};
  bool localEnabled = true, global = false, media = false, recording = false;
  void Function(PlayerAction)? onAction;
  bool get supportsGlobalHotkeys => globalHotkeysSupported;
  bool get supportsMediaKeys => mediaKeysSupported;
  String slot(PlayerAction a, bool system) =>
      '${system ? "global" : "local"}.${a.name}';
  int value(PlayerAction a, bool system) => bindings[slot(a, system)] ?? 0;
  Future<void> init() async {
    prefs = await SharedPreferences.getInstance();
    bindings.clear();
    for (final a in PlayerAction.values) {
      if (!a.supported) continue;
      for (final sys in [false, if (supportsGlobalHotkeys) true]) {
        final id = slot(a, sys);
        bindings[id] = prefs.getInt('keys.$id') ?? defaultKey(a, sys);
      }
    }
    localEnabled = prefs.getBool('keys.localEnabled') ?? true;
    global = prefs.getBool('keys.enabled') ?? false;
    media = prefs.getBool('keys.media') ?? false;
    lights.clear();
    for (final light in PlayerGlow.values) {
      if (prefs.getBool('glow.${light.name}') ?? true) lights.add(light);
    }
    effects.clear();
    for (final e in LyricEffect.values) {
      if (prefs.getBool('motion.${e.name}') ?? (e != LyricEffect.rise)) {
        effects.add(e);
      }
    }
    if (supportsGlobalHotkeys) {
      channel.setMethodCallHandler((call) async {
        if (call.method != PlayerKeysChannel.pressed || recording) return;
        final id = call.arguments as String;
        if (id == 'stop') {
          onStop?.call();
          return;
        }
        for (final a in PlayerAction.values) {
          if (id == slot(a, true) || id == 'media.${a.name}') {
            onAction?.call(a);
          }
        }
      });
    }
  }

  VoidCallback? onStop;
  int defaultKey(PlayerAction a, bool sys) =>
      !sys && a == PlayerAction.screen ? 122 : a.code + (sys ? 768 : 512);
  void setGlow(PlayerGlow light, bool enabled) {
    if (enabled) {
      lights.add(light);
    } else {
      lights.remove(light);
    }
    prefs.setBool('glow.${light.name}', enabled);
    notifyListeners();
  }

  void toggleEffect(LyricEffect e) {
    if (!effects.remove(e)) effects.add(e);
    prefs.setBool('motion.${e.name}', effects.contains(e));
    notifyListeners();
  }

  String? conflict(String id, int key) {
    if (key == 0) return null;
    for (final a in PlayerAction.values) {
      for (final sys in [false, true]) {
        if (slot(a, sys) != id && value(a, sys) == key) {
          final scopeName = sys ? '全局' : '程序内';
          return '已在$scopeName绑定「${a.label}」';
        }
      }
    }
    return null;
  }

  Future<void> bind(String id, int key) async {
    if (conflict(id, key) != null) return;
    bindings[id] = key;
    await prefs.setInt('keys.$id', key);
    await refresh();
  }

  Future<void> setLocalEnabled(bool v) async {
    if (localEnabled == v) return;
    localEnabled = v;
    await prefs.setBool('keys.localEnabled', v);
    notifyListeners();
  }

  Future<void> enable(bool isMedia, bool v) async {
    if (isMedia) {
      media = v;
    } else {
      global = v;
    }
    await prefs.setBool(isMedia ? 'keys.media' : 'keys.enabled', v);
    await refresh();
  }

  Future<void> reset({ShortcutScope? scope}) async {
    final targets = scope == null
        ? [false, true]
        : [scope == ShortcutScope.global];
    for (final a in PlayerAction.values) {
      for (final s in targets) {
        final id = slot(a, s);
        if (!bindings.containsKey(id)) continue;
        bindings[id] = defaultKey(a, s);
        await prefs.remove('keys.$id');
      }
    }
    await refresh();
  }

  Future<void> refresh() async {
    final requests = <String, int>{
      if (supportsGlobalHotkeys && global && !recording)
        for (final a in PlayerAction.values)
          if (value(a, true) != 0) slot(a, true): value(a, true),
      if (supportsMediaKeys && media && !recording) ...{
        'media.play': 179,
        'media.next': 176,
        'media.previous': 177,
        'stop': 178,
      },
    };
    if (supportsGlobalHotkeys) {
      try {
        occupied =
            (await channel.invokeListMethod<String>(
                      PlayerKeysChannel.replace,
                      requests,
                    ) ??
                    [])
                .toSet();
      } on PlatformException {
        occupied = requests.keys.toSet();
      } on MissingPluginException {
        occupied = requests.keys.toSet();
      }
    } else {
      occupied = {};
    }
    notifyListeners();
  }
}
