import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mikazsukis_playlist/common/platform_channels.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Live Android VPN / physical-network binding status returned by
/// `DirectNetworkController` via `lunote/network`.
class DirectNetworkStatus {
  final bool enabled;
  final bool vpnActive;
  final bool vpnBypassed;
  final bool vpnBypassBlocked;
  final String physicalTransport;

  const DirectNetworkStatus({
    required this.enabled,
    required this.vpnActive,
    required this.vpnBypassed,
    required this.vpnBypassBlocked,
    required this.physicalTransport,
  });

  factory DirectNetworkStatus.fromMap(Map<Object?, Object?> map) {
    return DirectNetworkStatus(
      enabled: map['enabled'] != false,
      vpnActive: map['vpnActive'] == true,
      vpnBypassed: map['vpnBypassed'] == true,
      vpnBypassBlocked: map['vpnBypassBlocked'] == true,
      physicalTransport: (map['physicalTransport'] ?? 'none').toString(),
    );
  }

  String get transportLabel => switch (physicalTransport) {
    'wifi' => 'Wi-Fi',
    'cellular' => '移动网络',
    'ethernet' => '以太网',
    'other' => '本地网络',
    _ => '物理网络',
  };

  String get consumerSummary {
    if (!enabled) return '已关闭直连绕过，当前跟随系统代理与 VPN';
    if (!vpnActive) return '当前未检测到系统 VPN，网易云直连已就绪';
    if (vpnBypassed) return '已绕过系统 VPN，正通过$transportLabel直连网易云';
    if (vpnBypassBlocked) {
      return '当前代理工具未允许应用绕过 VPN，请在代理软件（如 FlClash）的 VPN 设置中开启「允许绕过」，或将月律加入分应用直连名单';
    }
    return '检测到系统 VPN，正在等待可用物理网络';
  }
}

/// Coordinates cross-platform NetEase direct routing (bypassing local proxies
/// and Android VPN TUN interfaces when allowed) while temporarily yielding to
/// system routing for GitHub update fallbacks.
class DirectNetworkService {
  DirectNetworkService._internal();
  static final DirectNetworkService _instance =
      DirectNetworkService._internal();
  factory DirectNetworkService() => _instance;

  static const String prefKey = 'netease_direct_bypass';
  static const MethodChannel _channel = DirectNetworkChannel.channel;

  bool _directBypassEnabled = true;
  bool get directBypassEnabled => _directBypassEnabled;

  @visibleForTesting
  bool? platformIsAndroidOverride;

  @visibleForTesting
  bool? supportsNativeNetworkChannelOverride;

  bool get _isAndroid =>
      platformIsAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

  bool get _supportsNativeNetworkChannel =>
      supportsNativeNetworkChannelOverride ??
      (_isAndroid ||
          (!kIsWeb &&
              (Platform.isWindows || Platform.isMacOS || Platform.isLinux)));

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _directBypassEnabled = prefs.getBool(prefKey) ?? true;
    } catch (_) {
      _directBypassEnabled = true;
    }
    await _syncNative();
  }

  Future<DirectNetworkStatus?> setDirectBypassEnabled(bool enabled) async {
    _directBypassEnabled = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefKey, enabled);
    } catch (_) {}
    return _syncNative();
  }

  Future<DirectNetworkStatus?> _syncNative() async {
    if (!_supportsNativeNetworkChannel) return null;
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        DirectNetworkChannel.setDirectBypass,
        _directBypassEnabled,
      );
      if (raw != null) return DirectNetworkStatus.fromMap(raw);
    } on MissingPluginException {
      // Ignore in unit tests or unsupported runners.
    } on PlatformException {
      // Ignore transient platform channel errors.
    }
    return null;
  }

  Future<DirectNetworkStatus?> queryAndroidStatus() async {
    if (!_isAndroid) return null;
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        DirectNetworkChannel.getStatus,
      );
      if (raw != null) return DirectNetworkStatus.fromMap(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
    return null;
  }

  /// Temporarily yields Android physical-network VPN bypass while running
  /// [action] (for example, hitting `api.github.com` or `github.com` updates),
  /// restoring direct NetEase routing immediately in `finally`.
  Future<T> withSystemRouting<T>(Future<T> Function() action) async {
    if (!_isAndroid || !_directBypassEnabled) {
      return action();
    }
    var held = false;
    try {
      await _channel.invokeMethod<void>(DirectNetworkChannel.beginSystemRoute);
      held = true;
    } on MissingPluginException {
      // No native bridge in headless tests.
    } on PlatformException {
      // Continue with current route.
    }
    try {
      return await action();
    } finally {
      if (held) {
        try {
          await _channel.invokeMethod<void>(
            DirectNetworkChannel.endSystemRoute,
          );
        } catch (_) {}
      }
    }
  }
}
