import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/invite_monitor.dart';

void main() {
  testWidgets('events coalesce, do not overlap, and stop when inactive', (
    tester,
  ) async {
    var calls = 0;
    final response = Completer<bool>();
    final monitor = InviteMonitor(() {
      calls++;
      return response.future;
    });
    monitor.update(true);
    monitor.update(true);
    await tester.pump(const Duration(milliseconds: 300));
    monitor.update(true);
    await tester.pump(const Duration(minutes: 1));
    expect(calls, 1);
    response.complete(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, 2);
    monitor.update(false);
    await tester.pump(const Duration(minutes: 2));
    expect(calls, 2);
  });

  testWidgets('failure backs off and a fresh event wakes the monitor', (
    tester,
  ) async {
    var calls = 0;
    final monitor = InviteMonitor(() async => ++calls > 1);
    monitor.update(true);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(seconds: 21));
    expect(calls, 1);
    monitor.update(true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, 2);
    await tester.pump(const Duration(seconds: 20));
    expect(calls, 3);
    monitor.update(false);
  });
}
