import 'package:flutter/services.dart';

/// Canonical native platform [MethodChannel] definitions and method/action names.
///
/// Wire names are kept verbatim to remain backwards-compatible across the
/// Android, Windows, macOS, and Linux native runners. See `docs/INTERFACES.md`
/// for the full cross-platform argument and return-type matrix.

abstract final class AudioOutputChannel {
  static const String name = 'lunote/audio_output';
  static const MethodChannel channel = MethodChannel(name);
  static const String defaultChanged = 'defaultOutputChanged';
}

abstract final class DesktopLyricsChannel {
  static const String name = 'mikazsuki/desktop_lyrics';
  static const MethodChannel channel = MethodChannel(name);

  // Dart -> Native
  static const String capabilities = 'capabilities';
  static const String listFonts = 'listFonts';
  static const String pickFont = 'pickFont';
  static const String permission = 'permission';
  static const String show = 'show';
  static const String hide = 'hide';
  static const String update = 'update';
  static const String setPosition = 'setPosition';
  static const String getPosition = 'getPosition';
  static const String resetPosition = 'resetPosition';

  // Native -> Dart
  static const String onAction = 'onAction';

  // Overlay actions delivered via [onAction]
  static const String actionPrev = 'prev';
  static const String actionToggle = 'toggle';
  static const String actionNext = 'next';
  static const String actionToggleMode = 'toggleMode';
  static const String actionMenuTranslation = 'menuTranslation';
  static const String actionLock = 'lock';
  static const String actionClose = 'close';
  static const String actionMoved = 'moved';
}

abstract final class TrayChannel {
  static const String name = 'mikazsuki/tray';
  static const MethodChannel channel = MethodChannel(name);

  // Dart -> Native
  static const String enable = 'enable';
  static const String quit = 'quit';
  static const String menu = 'menu';
  static const String updateMenu = 'updateMenu';
  static const String setWindowTheme = 'setWindowTheme';

  // Native -> Dart
  static const String requestMenu = 'requestMenu';
  static const String onAction = 'onAction';

  // Tray actions
  static const String actionShow = 'show';
  static const String actionRestored = 'restored';
  static const String actionPrevious = 'previous';
  static const String actionPlay = 'play';
  static const String actionNext = 'next';
  static const String actionLike = 'like';
  static const String actionLoop = 'loop';
  static const String actionMini = 'mini';
  static const String actionScreen = 'screen';
  static const String actionLyrics = 'lyrics';
  static const String actionSettings = 'settings';
  static const String actionQuit = 'quit';
}

abstract final class PlayerKeysChannel {
  static const String name = 'mikazsuki/player_keys';
  static const MethodChannel channel = MethodChannel(name);

  // Dart -> Native
  static const String replace = 'replace';

  // Native -> Dart
  static const String pressed = 'pressed';
}

abstract final class StorageChannel {
  static const String name = 'lunote/storage';
  static const MethodChannel channel = MethodChannel(name);

  // Dart -> Native
  static const String pick = 'pick';
  static const String resolve = 'resolve';
  static const String appSize = 'appSize';
  static const String exportFile = 'export';
}

abstract final class SessionLevelChannel {
  static const String name = 'lunote/session_level';
  static const MethodChannel channel = MethodChannel(name);

  // Dart -> Native
  static const String peak = 'peak';
}

abstract final class UpdaterChannel {
  static const String name = 'com.mikazsuki.playlist/updater';
  static const MethodChannel channel = MethodChannel(name);

  // Dart -> Native
  static const String openUrl = 'openUrl';
  static const String installApk = 'installApk';
  static const String supportedAbis = 'supportedAbis';
}

abstract final class DirectNetworkChannel {
  static const String name = 'lunote/network';
  static const MethodChannel channel = MethodChannel(name);

  // Dart -> Native
  static const String setDirectBypass = 'setDirectBypass';
  static const String getStatus = 'getStatus';
  static const String beginSystemRoute = 'beginSystemRoute';
  static const String endSystemRoute = 'endSystemRoute';
}
