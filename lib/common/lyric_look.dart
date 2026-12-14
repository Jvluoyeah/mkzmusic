import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

final lyricLook = LyricLook();

class LyricLook extends ChangeNotifier {
  SharedPreferences? _prefs;
  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    notifyListeners();
  }

  String _key(String mode, String name) => 'lyricLook.$mode.$name';

  Map<String, num> values(String mode, {required bool menu}) {
    final bar = mode == 'taskbar';
    final defaults = <String, num>{
      'ink': 0,
      'bold': 0,
      if (bar) 'fontSize': menu ? 13.0 : 16.0,
      if (!bar || !menu) ...{
        'paper': 0xff161822,
        'opacity': 65,
        'radius': 14,
        'align': 1,
        if (bar) 'crossSize': 36,
        if (!menu) 'notify': 0,
      },
    };
    return defaults.map((k, v) {
      final stored = _prefs?.get(_key(mode, k));
      return MapEntry(
        k,
        stored is num && stored.runtimeType == v.runtimeType ? stored : v,
      );
    });
  }

  Future<void> set(String mode, String name, num value) async {
    final p = _prefs;
    if (p == null) return;
    final key = _key(mode, name);
    final saved = value is int
        ? p.setInt(key, value)
        : p.setDouble(key, value.toDouble());
    notifyListeners();
    await saved;
  }

  Future<void> reset(String mode) async {
    final p = _prefs;
    if (p == null) return;
    await Future.wait(
      p.getKeys().where((k) => k.startsWith('lyricLook.$mode.')).map(p.remove),
    );
    notifyListeners();
  }
}
