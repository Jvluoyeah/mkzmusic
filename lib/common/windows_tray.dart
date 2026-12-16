import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const trayChannel = MethodChannel('mikazsuki/tray');
final trayEnabled = ValueNotifier(false);

bool get traySupported => !kIsWeb && (Platform.isWindows || Platform.isLinux);

Future<bool> configureTray([bool? requested]) async {
  if (!traySupported) return false;
  final prefs = await SharedPreferences.getInstance();
  final value = requested ?? prefs.getBool('windowsTray') ?? false;
  try {
    if (await trayChannel.invokeMethod<bool>('enable', value) != true) {
      return false;
    }
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
  trayEnabled.value = value;
  if (requested != null) await prefs.setBool('windowsTray', value);
  return true;
}

Future<void> updateLinuxTrayMenu(List<(String, String)> items) async {
  if (kIsWeb || !Platform.isLinux || !trayEnabled.value) return;
  try {
    await trayChannel.invokeMethod<void>(
      'updateMenu',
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
