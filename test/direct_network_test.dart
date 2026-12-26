import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/direct_network_service.dart';
import 'package:mikazsukis_playlist/common/netease_network.dart';
import 'package:mikazsukis_playlist/common/platform_channels.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DirectNetworkService().platformIsAndroidOverride = null;
    DirectNetworkService().supportsNativeNetworkChannelOverride = null;
    await DirectNetworkService().init();
  });

  tearDown(() {
    DirectNetworkService().platformIsAndroidOverride = null;
    DirectNetworkService().supportsNativeNetworkChannelOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DirectNetworkChannel.channel, null);
  });

  test('isDirectNeteaseHost covers expanded NetEase & CDN suffixes', () {
    for (final host in [
      'music.163.com',
      'm701.music.126.net',
      'm804.music.126.net',
      'wanproxy.127.net',
      'interface.music.ntes53.netease.com',
      'ac.dun.163yun.com',
      'mail.126.com',
      'cdn.163.cn',
      'm704.music.126.net.163jiasu.com',
      'm801.music.126.net.166cdn.com',
      'static.ydstatic.com',
    ]) {
      expect(isDirectNeteaseHost(host), isTrue, reason: host);
    }
    for (final host in [
      '',
      'github.com',
      'api.github.com',
      'objects.githubusercontent.com',
      'music.mikazsuki.top',
      'not163jiasu.com',
    ]) {
      expect(isDirectNeteaseHost(host), isFalse, reason: host);
    }
  });

  test('isSystemProxyPreferredHost matches only GitHub hosts', () {
    expect(isSystemProxyPreferredHost('github.com'), isTrue);
    expect(isSystemProxyPreferredHost('api.github.com'), isTrue);
    expect(isSystemProxyPreferredHost('objects.githubusercontent.com'), isTrue);
    expect(isSystemProxyPreferredHost('music.mikazsuki.top'), isFalse);
    expect(isSystemProxyPreferredHost('m801.music.126.net'), isFalse);
  });

  test('DirectNetworkService syncs toggle and system-route holds on Android', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DirectNetworkChannel.channel, (call) async {
          calls.add(call);
          if (call.method == DirectNetworkChannel.setDirectBypass ||
              call.method == DirectNetworkChannel.getStatus) {
            return {
              'enabled': call.method == DirectNetworkChannel.setDirectBypass
                  ? call.arguments
                  : DirectNetworkService().directBypassEnabled,
              'vpnActive': true,
              'vpnBypassed': call.arguments != false,
              'vpnBypassBlocked': false,
              'physicalTransport': 'wifi',
            };
          }
          return null;
        });

    final svc = DirectNetworkService();
    svc.platformIsAndroidOverride = true;
    await svc.init();
    expect(svc.directBypassEnabled, isTrue);
    expect(calls.last.method, DirectNetworkChannel.setDirectBypass);
    expect(calls.last.arguments, isTrue);

    final status = await svc.queryAndroidStatus();
    expect(status, isNotNull);
    expect(status!.vpnActive, isTrue);
    expect(status.vpnBypassed, isTrue);
    expect(status.consumerSummary, contains('Wi-Fi'));

    // withSystemRouting always balances begin/end even when action throws.
    calls.clear();
    await expectLater(
      svc.withSystemRouting<void>(() async => throw StateError('boom')),
      throwsStateError,
    );
    expect(
      calls.map((c) => c.method).toList(),
      [
        DirectNetworkChannel.beginSystemRoute,
        DirectNetworkChannel.endSystemRoute,
      ],
    );

    // Disabling bypass persists and skips system-route hold calls.
    calls.clear();
    final disabledStatus = await svc.setDirectBypassEnabled(false);
    expect(svc.directBypassEnabled, isFalse);
    expect(disabledStatus?.enabled, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(DirectNetworkService.prefKey), isFalse);

    calls.clear();
    final res = await svc.withSystemRouting(() async => 42);
    expect(res, 42);
    expect(calls, isEmpty);
  });

  test('DirectNetworkService syncs toggle on desktop without Android-only VPN calls', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DirectNetworkChannel.channel, (call) async {
          calls.add(call);
          return null;
        });

    final svc = DirectNetworkService();
    svc.platformIsAndroidOverride = false;
    svc.supportsNativeNetworkChannelOverride = true;
    await svc.init();
    expect(calls.map((c) => c.method).toList(), [
      DirectNetworkChannel.setDirectBypass,
    ]);
    expect(calls.last.arguments, isTrue);

    calls.clear();
    final disabled = await svc.setDirectBypassEnabled(false);
    expect(disabled, isNull);
    expect(calls.map((c) => c.method).toList(), [
      DirectNetworkChannel.setDirectBypass,
    ]);
    expect(calls.last.arguments, isFalse);

    calls.clear();
    expect(await svc.queryAndroidStatus(), isNull);
    expect(await svc.withSystemRouting(() async => 'ok'), 'ok');
    expect(calls, isEmpty);
  });

  test('DirectNetworkStatus reports blocked VPN clearly for users', () {
    final blocked = DirectNetworkStatus.fromMap(const {
      'enabled': true,
      'vpnActive': true,
      'vpnBypassed': false,
      'vpnBypassBlocked': true,
      'physicalTransport': 'wifi',
    });
    expect(blocked.vpnBypassBlocked, isTrue);
    expect(blocked.consumerSummary, contains('允许绕过'));
  });
}
