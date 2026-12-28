import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/windows_tray.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Linux enables the tray by default and remembers an explicit opt-out',
    () async {
      SharedPreferences.setMockInitialValues({});
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final requests = <bool>[];
      messenger.setMockMethodCallHandler(trayChannel, (call) async {
        expect(call.method, 'enable');
        requests.add(call.arguments as bool);
        return true;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(trayChannel, null);
        trayEnabled.value = false;
      });

      await configureTray();
      expect(trayEnabled.value, isTrue);
      await configureTray(false);
      await configureTray();
      expect(trayEnabled.value, isFalse);
      expect(requests, [true, false, false]);
    },
    skip: !Platform.isLinux,
  );
}
