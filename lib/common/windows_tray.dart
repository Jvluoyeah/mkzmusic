import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'platform_channels.dart';

const String kTrayPrefKey = 'windowsTray';
const MethodChannel trayChannel = TrayChannel.channel;
final trayEnabled = ValueNotifier(false);

bool get traySupported => !kIsWeb && (Platform.isWindows || Platform.isLinux);

Future<bool> configureTray([bool? requested]) async {
  if (!traySupported) return false;
  final prefs = await SharedPreferences.getInstance();
  final value = requested ?? prefs.getBool(kTrayPrefKey) ?? Platform.isLinux;
  try {
    if (await trayChannel.invokeMethod<bool>(TrayChannel.enable, value) !=
        true) {
      return false;
    }
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
  trayEnabled.value = value;
  if (requested != null) await prefs.setBool(kTrayPrefKey, value);
  return true;
}

Future<int?> showWindowsTrayMenu(List<String> labels) async {
  if (kIsWeb || !Platform.isWindows) return null;
  try {
    return await trayChannel.invokeMethod<int>(TrayChannel.menu, labels);
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

Future<void> quitTray() async {
  if (!traySupported) return;
  await trayChannel.invokeMethod<void>(TrayChannel.quit);
}

String? _lastLinuxWindowTheme;

Future<void> syncLinuxWindowTheme(ThemeMode mode) async {
  if (kIsWeb || !Platform.isLinux) return;
  final wire = switch (mode) {
    ThemeMode.dark => 'dark',
    ThemeMode.light => 'light',
    ThemeMode.system => 'system',
  };
  if (_lastLinuxWindowTheme == wire) return;
  _lastLinuxWindowTheme = wire;
  try {
    await trayChannel.invokeMethod<void>(TrayChannel.setWindowTheme, wire);
  } on PlatformException {
    // Ignore on runners without GTK header bar theme sync.
  } on MissingPluginException {
    // Ignore in tests or older runners.
  }
}

Future<void> updateLinuxTrayMenu(List<(String, String)> items) async {
  if (kIsWeb || !Platform.isLinux || !trayEnabled.value) return;
  try {
    await trayChannel.invokeMethod<void>(
      TrayChannel.updateMenu,
      items
          .map((item) => {'label': item.$1, 'action': item.$2})
          .toList(growable: false),
    );
  } on PlatformException {
    // Ignore transient tray menu sync errors.
  } on MissingPluginException {
    // Ignore on runners without tray channel support.
  }
}
