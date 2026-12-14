import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const trayChannel = MethodChannel('mikazsuki/tray');
final trayEnabled = ValueNotifier(false);

Future<bool> configureTray([bool? requested]) async {
  final prefs = await SharedPreferences.getInstance();
  final value = requested ?? prefs.getBool('windowsTray') ?? false;
  if (await trayChannel.invokeMethod<bool>('enable', value) != true)
    return false;
  trayEnabled.value = value;
  if (requested != null) await prefs.setBool('windowsTray', value);
  return true;
}
