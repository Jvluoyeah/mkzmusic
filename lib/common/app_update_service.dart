import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'linux_update.dart';
import 'update_mirror_speed.dart';
import 'mikazsuki_music_handler.dart';
import 'windows_tray.dart';
import 'windows_preferences.dart';
import 'desktop_lyrics_service.dart';
import 'direct_network_service.dart';
import 'netease_network.dart';
import 'platform_channels.dart';

enum DownloadSource {
  auto('自动选择', '下载前测速，优先使用最快的镜像，失败时自动换源。'),
  mirror('官网主镜像', '优先使用官网主镜像，失败时切换到官网备用镜像。'),
  backup('官网备用镜像', '只使用官网备用镜像。'),
  ghProxy('GH-Proxy · org', '通过 gh-proxy.org 下载并校验安装包。'),
  ghProxyCom('GH-Proxy · com', '通过 gh-proxy.com 下载并校验安装包。'),
  github('仅 GitHub 原版', '直接从 GitHub Releases 下载安装包。');

  const DownloadSource(this.label, this.description);
  final String label;
  final String description;
  static const key = 'update_download_source';
  static Future<DownloadSource> load() async {
    final saved = (await SharedPreferences.getInstance()).getString(key);
    return values.firstWhere((v) => v.name == saved, orElse: () => auto);
  }

  Future<void> save() async {
    await (await SharedPreferences.getInstance()).setString(key, name);
  }
}

class AppReleaseAsset {
  final String name;
  final String downloadUrl;
  final int size;
  final String? digest;

  const AppReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.size,
    this.digest,
  });

  bool get isAppImage => name.toLowerCase().endsWith('.appimage');

  List<String> urls(DownloadSource source) {
    const prefix = '${AppUpdateService.githubReleasesWebUrl}/download/';
    if (!downloadUrl.startsWith(prefix) || !RegExp(r'^[\w.-]+$').hasMatch(name)) {
      return [];
    }
    final path = downloadUrl.substring(prefix.length);
    final parts = path.split('/');
    if (parts.length != 2 ||
        parts.last != name ||
        !RegExp(
          r'^v?\d+\.\d+(\.\d+)?(\+\d+)?$',
          caseSensitive: false,
        ).hasMatch(parts.first)) {
      return [];
    }
    return [
      if (source == DownloadSource.auto || source == DownloadSource.mirror)
        '${AppUpdateService.releasePageUrl}/gh-dl/$path',
      if (source == DownloadSource.auto ||
          source == DownloadSource.mirror ||
          source == DownloadSource.backup)
        '${AppUpdateService.fallbackReleasePageUrl}gh-dl/$path',
      if (RegExp(r'^sha256:[a-fA-F0-9]{64}$').hasMatch(digest ?? '')) ...[
        if (source == DownloadSource.auto || source == DownloadSource.ghProxy)
          'https://gh-proxy.org/$downloadUrl',
        if (source == DownloadSource.auto ||
            source == DownloadSource.ghProxyCom)
          'https://gh-proxy.com/$downloadUrl',
      ],
      if (source == DownloadSource.auto || source == DownloadSource.github)
        downloadUrl,
    ];
  }

  Future<bool> verify(File file) async {
    final bytes = await file.length();
    if (bytes == 0 || (size > 0 && bytes != size)) return false;
    if (digest == null || digest!.isEmpty) return bytes > 10240;
    return 'sha256:${await sha256.bind(file.openRead()).first}' ==
        digest!.toLowerCase();
  }

  String get formattedSize {
    if (size <= 0) return '';
    final mb = size / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    return '${(size / 1024).toStringAsFixed(0)} KB';
  }
}

class AppReleaseInfo {
  final String tagName;
  final String version;
  final String title;
  final String changelog;
  final String htmlUrl;
  final DateTime? publishedAt;
  final List<AppReleaseAsset> assets;

  const AppReleaseInfo({
    required this.tagName,
    required this.version,
    required this.title,
    required this.changelog,
    required this.htmlUrl,
    required this.publishedAt,
    required this.assets,
  });

  /// Parses optional hidden release-note directive:
  /// - `<!-- force-update -->` forces all older versions to update.
  /// - `<!-- force-update-from: 1.2.0 -->` forces versions <= 1.2.0 to update.
  bool get requiresForceUpdate =>
      requiresForceUpdateFor(AppUpdateService.currentVersion);

  bool requiresForceUpdateFor(String localVersion) {
    if (!AppUpdateService.isNewerVersion(version, localVersion)) return false;
    final body = changelog;
    if (RegExp(r'<!--\s*force-update\s*-->', caseSensitive: false)
        .hasMatch(body)) {
      return true;
    }
    final match = RegExp(
      r'<!--\s*force-update-from:\s*([vV]?\d+\.\d+(?:\.\d+)?)\s*-->',
      caseSensitive: false,
    ).firstMatch(body);
    if (match == null) return false;
    final ceiling = AppUpdateService.normalizeVersion(match.group(1)!);
    final local = AppUpdateService.normalizeVersion(localVersion);
    return !AppUpdateService.isNewerVersion(local, ceiling);
  }

  /// User-facing changelog with internal HTML comment directives and the
  /// GitHub Release quick-download badge block stripped.
  String get displayChangelog => changelog
      .replaceAll(
        RegExp(
          r'<!--\s*lunote-download-menu-start\s*-->[\s\S]*?<!--\s*lunote-download-menu-end\s*-->',
          caseSensitive: false,
        ),
        '',
      )
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '')
      .trim();

  /// Picks the best installer/package asset for the current OS & CPU ABI.
  AppReleaseAsset? get matchingPlatformAsset {
    final isWin = !kIsWeb && Platform.isWindows;
    var preferWindowsInstaller = false;
    if (isWin) {
      try {
        final appDir = File(Platform.resolvedExecutable).parent.path;
        preferWindowsInstaller = File(
          '$appDir${Platform.pathSeparator}unins000.exe',
        ).existsSync();
      } catch (_) {}
    }
    final isAndroid = !kIsWeb && Platform.isAndroid;
    return matchAssetForPlatform(
      isAndroid: isAndroid,
      androidAbis: isAndroid ? AppUpdateService.resolvedAndroidAbis : const [],
      isWindows: isWin,
      preferWindowsInstaller: preferWindowsInstaller,
      isLinuxX64:
          !kIsWeb && Platform.isLinux && Platform.version.contains('linux_x64'),
      linuxPackage: !kIsWeb && Platform.isLinux
          ? LinuxPackage.current
          : LinuxPackage.deb,
      isMacOS: !kIsWeb && Platform.isMacOS,
    );
  }

  /// Classifies an Android APK asset filename into a normalized ABI bucket
  /// (`arm64-v8a`, `armeabi-v7a`, `x86_64`, `x86`, or `universal`).
  @visibleForTesting
  static String apkAbiTag(String assetName) {
    final lower = assetName.toLowerCase();
    if (lower.contains('arm64-v8a') ||
        lower.contains('arm64_v8a') ||
        lower.contains('armv8')) {
      return 'arm64-v8a';
    }
    if (lower.contains('armeabi-v7a') ||
        lower.contains('armeabi_v7a') ||
        lower.contains('armv7')) {
      return 'armeabi-v7a';
    }
    if (lower.contains('x86_64') ||
        lower.contains('x86-64') ||
        lower.contains('x64')) {
      return 'x86_64';
    }
    if (RegExp(r'(?:^|[-_])x86(?:[-_.]|$)').hasMatch(lower)) {
      return 'x86';
    }
    return 'universal';
  }

  static String? _normalizeAbi(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'arm64-v8a' || lower == 'arm64_v8a' || lower == 'aarch64' || lower == 'armv8') {
      return 'arm64-v8a';
    }
    if (lower == 'armeabi-v7a' || lower == 'armeabi_v7a' || lower == 'armeabi' || lower == 'armv7') {
      return 'armeabi-v7a';
    }
    if (lower == 'x86_64' || lower == 'x86-64' || lower == 'amd64' || lower == 'x64') {
      return 'x86_64';
    }
    if (lower == 'x86' || lower == 'i686') {
      return 'x86';
    }
    return null;
  }

  @visibleForTesting
  AppReleaseAsset? matchAssetForPlatform({
    bool isAndroid = false,
    List<String> androidAbis = const [],
    bool isWindows = false,
    bool preferWindowsInstaller = false,
    bool isLinuxX64 = false,
    LinuxPackage linuxPackage = LinuxPackage.deb,
    bool isMacOS = false,
  }) {
    if (assets.isEmpty) return null;
    if (isAndroid) {
      final apks = assets
          .where((a) => a.name.toLowerCase().endsWith('.apk'))
          .toList(growable: false);
      if (apks.isEmpty) return null;
      for (final rawAbi in androidAbis) {
        final target = _normalizeAbi(rawAbi);
        if (target == null) continue;
        for (final apk in apks) {
          if (apkAbiTag(apk.name) == target) return apk;
        }
      }
      for (final apk in apks) {
        if (apkAbiTag(apk.name) == 'universal') return apk;
      }
      return apks.first;
    }
    if (isWindows) {
      final winExe = _firstWhereOrNull(
        (a) =>
            a.name.toLowerCase().contains('windows') &&
            a.name.toLowerCase().endsWith('.exe'),
      );
      final winZip = _firstWhereOrNull(
        (a) =>
            a.name.toLowerCase().contains('windows') &&
            a.name.toLowerCase().endsWith('.zip'),
      );
      final anyExe = _firstWhereOrNull(
        (a) => a.name.toLowerCase().endsWith('.exe'),
      );
      return preferWindowsInstaller
          ? (winExe ?? anyExe ?? winZip)
          : (winZip ?? winExe ?? anyExe);
    }
    if (isLinuxX64) {
      if (linuxPackage != LinuxPackage.deb) {
        final suffix = linuxPackage == LinuxPackage.rpm
            ? 'linux-x86_64.rpm'
            : 'linux-x86_64.appimage';
        return _firstWhereOrNull((a) => a.name.toLowerCase().endsWith(suffix));
      }
      return _firstWhereOrNull(
            (a) => a.name.toLowerCase().endsWith('linux-amd64.deb'),
          ) ??
          _firstWhereOrNull((a) => a.name.toLowerCase().endsWith('amd64.deb'));
    }
    if (isMacOS) {
      return _firstWhereOrNull((a) => a.name.toLowerCase().endsWith('.dmg'));
    }
    return null;
  }

  AppReleaseAsset? _firstWhereOrNull(bool Function(AppReleaseAsset) test) {
    for (final a in assets) {
      if (test(a)) return a;
    }
    return null;
  }
}

class UpdateCheckResult {
  final bool hasUpdate;
  final AppReleaseInfo? latest;
  final String? error;

  const UpdateCheckResult({required this.hasUpdate, this.latest, this.error});
}

class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService _instance = AppUpdateService._();
  factory AppUpdateService() => _instance;

  /// Keep in sync with pubspec.yaml version (major.minor.patch).
  static const String currentVersion = '1.4.3';
  static const MethodChannel _updaterChannel = UpdaterChannel.channel;
  static const String releasePageUrl = 'https://music.mikazsuki.top';
  static const String fallbackReleasePageUrl = 'https://mikazsuki.top/music/';
  static const String githubReleasesWebUrl =
      'https://github.com/Jvluoyeah/mkzmusic/releases';
  static const String _prefDismissedVersion = 'update_dismissed_version';

  static const List<String> _releaseEndpoints = [
    'https://music.mikazsuki.top/api/releases',
    'https://mikazsuki.top/music/api/releases',
    'https://api.github.com/repos/Jvluoyeah/mkzmusic/releases?per_page=10',
  ];

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      headers: const {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'MikazsukisPlaylist/$currentVersion',
      },
    ),
  );

  bool _startupChecked = false;
  static List<String>? _cachedAndroidAbis;

  /// Best-effort synchronous list of supported Android CPU ABIs in priority
  /// order (prefers native `Build.SUPPORTED_ABIS` once fetched, falling back
  /// to the Dart VM's `Platform.version` architecture tag).
  static List<String> get resolvedAndroidAbis {
    final cached = _cachedAndroidAbis;
    if (cached != null && cached.isNotEmpty) return cached;
    return inferAndroidAbisFromPlatformVersion(Platform.version);
  }

  @visibleForTesting
  static List<String> inferAndroidAbisFromPlatformVersion(String version) {
    final lower = version.toLowerCase();
    if (lower.contains('android_arm64') || lower.contains('arm64')) {
      return const ['arm64-v8a', 'armeabi-v7a'];
    }
    if (lower.contains('android_x64') ||
        lower.contains('x86_64') ||
        lower.contains('x64')) {
      return const ['x86_64'];
    }
    if (lower.contains('android_arm')) {
      return const ['armeabi-v7a'];
    }
    return const [];
  }

  @visibleForTesting
  static void resetAndroidAbiCacheForTest() {
    _cachedAndroidAbis = null;
  }

  /// Queries Android's `Build.SUPPORTED_ABIS` over [UpdaterChannel] once and
  /// caches the ordered ABI list for [AppReleaseInfo.matchingPlatformAsset].
  Future<List<String>> ensureAndroidAbisLoaded() async {
    if (kIsWeb || !Platform.isAndroid) return const [];
    final cached = _cachedAndroidAbis;
    if (cached != null && cached.isNotEmpty) return cached;
    try {
      final raw = await _updaterChannel.invokeListMethod<String>(
        UpdaterChannel.supportedAbis,
      );
      final cleaned = (raw ?? const <String>[])
          .map((e) => e.trim().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
      if (cleaned.isNotEmpty) {
        _cachedAndroidAbis = cleaned;
        return cleaned;
      }
    } catch (_) {
      // Fallback to Dart VM Platform.version inference below.
    }
    final fallback = inferAndroidAbisFromPlatformVersion(Platform.version);
    if (fallback.isNotEmpty) _cachedAndroidAbis = fallback;
    return fallback;
  }

  static String normalizeVersion(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1);
    }
    final plusIdx = v.indexOf('+');
    if (plusIdx != -1) v = v.substring(0, plusIdx);
    final dashIdx = v.indexOf('-');
    if (dashIdx != -1) v = v.substring(0, dashIdx);
    return v.trim();
  }

  /// Returns true if [remote] is strictly newer than [local].
  static bool isNewerVersion(String remote, String local) {
    final rParts = normalizeVersion(
      remote,
    ).split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final lParts = normalizeVersion(
      local,
    ).split('.').map((e) => int.tryParse(e) ?? 0).toList();
    if (rParts.isEmpty || rParts.every((e) => e == 0)) return false;
    final len = rParts.length > lParts.length ? rParts.length : lParts.length;
    for (var i = 0; i < len; i++) {
      final r = i < rParts.length ? rParts[i] : 0;
      final l = i < lParts.length ? lParts[i] : 0;
      if (r != l) return r > l;
    }
    return false;
  }

  Future<UpdateCheckResult> checkForUpdate() async {
    if (!kIsWeb && Platform.isAndroid) {
      await ensureAndroidAbisLoaded();
    }
    for (final endpoint in _releaseEndpoints) {
      try {
        final uri = Uri.parse(endpoint);
        final response = isSystemProxyPreferredHost(uri.host)
            ? await DirectNetworkService().withSystemRouting(
                () => _dio.get<dynamic>(endpoint),
              )
            : await _dio.get<dynamic>(endpoint);
        if (response.statusCode != 200 || response.data == null) continue;
        final parsed = _parseReleasesPayload(response.data);
        if (parsed != null) {
          final hasNew = isNewerVersion(parsed.version, currentVersion);
          return UpdateCheckResult(hasUpdate: hasNew, latest: parsed);
        }
      } catch (e) {
        debugPrint('Update check failed on $endpoint: $e');
      }
    }
    return const UpdateCheckResult(hasUpdate: false, error: '暂时无法连接更新服务，请稍后重试');
  }

  AppReleaseInfo? _parseReleasesPayload(dynamic data) {
    final list = <Map<String, dynamic>>[];
    if (data is List) {
      for (final item in data) {
        if (item is Map) list.add(Map<String, dynamic>.from(item));
      }
    } else if (data is Map) {
      list.add(Map<String, dynamic>.from(data));
    }
    if (list.isEmpty) return null;

    AppReleaseInfo? bestSemver;
    final stableTag = RegExp(
      r'^v?\d+\.\d+(\.\d+)?(\+\d+)?$',
      caseSensitive: false,
    );
    for (final raw in list) {
      if (raw['draft'] == true || raw['prerelease'] == true) continue;
      final tag = (raw['tag_name'] ?? '').toString().trim();
      if (!stableTag.hasMatch(tag)) continue;
      final version = normalizeVersion(tag);
      final assetsRaw = raw['assets'] as List? ?? const [];
      final assets = assetsRaw
          .whereType<Map>()
          .map((a) {
            return AppReleaseAsset(
              name: (a['name'] ?? '').toString(),
              downloadUrl: (a['browser_download_url'] ?? '').toString(),
              digest: a['digest']?.toString(),
              size: (a['size'] as num?)?.toInt() ?? 0,
            );
          })
          .where((a) => a.downloadUrl.isNotEmpty)
          .toList();

      final info = AppReleaseInfo(
        tagName: tag,
        version: version,
        title: (raw['name'] ?? tag).toString().trim(),
        changelog: (raw['body'] ?? '').toString().trim(),
        htmlUrl: (raw['html_url'] ?? releasePageUrl).toString(),
        publishedAt: DateTime.tryParse((raw['published_at'] ?? '').toString()),
        assets: assets,
      );

      if (bestSemver == null ||
          isNewerVersion(info.version, bestSemver.version)) {
        bestSemver = info;
      }
    }
    return bestSemver;
  }

  /// Builds a UTF-8 BOM PowerShell 5.1 script for portable Windows ZIP updates
  /// that cleans itself up in a `finally` block.
  @visibleForTesting
  static String buildWindowsZipUpdateScript({
    required int processId,
    required String zipPath,
    required String appDir,
    required String exePath,
  }) {
    final escapedZip = zipPath.replaceAll("'", "''");
    final escapedAppDir = appDir.replaceAll("'", "''");
    final escapedExe = exePath.replaceAll("'", "''");
    return '\uFEFF'
        "\$ErrorActionPreference = 'Stop'\r\n"
        "try {\r\n"
        "  \$player = Get-Process -Id $processId -ErrorAction SilentlyContinue\r\n"
        "  if (\$player -and -not \$player.WaitForExit(15000)) { exit 1 }\r\n"
        "  Expand-Archive -LiteralPath '$escapedZip' -DestinationPath '$escapedAppDir' -Force\r\n"
        "  Start-Process -FilePath '$escapedExe' -WorkingDirectory '$escapedAppDir'\r\n"
        "} finally {\r\n"
        "  Remove-Item -LiteralPath \$PSCommandPath -Force -ErrorAction SilentlyContinue\r\n"
        "}\r\n";
  }

  /// Opens a URL in the system browser on desktop & Android.
  Future<bool> openExternalUrl(String url) async {
    final parsed = Uri.tryParse(url.trim());
    if (parsed == null ||
        !const {'http', 'https', 'file'}.contains(parsed.scheme.toLowerCase())) {
      return false;
    }
    final safeUrl = parsed.toString();
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final ok = await _updaterChannel.invokeMethod<bool>(
          UpdaterChannel.openUrl,
          {'url': safeUrl},
        );
        return ok == true;
      }
      if (!kIsWeb && Platform.isWindows) {
        await Process.run('explorer.exe', [safeUrl]);
        return true;
      }
      if (!kIsWeb && Platform.isMacOS) {
        await Process.run('open', [safeUrl]);
        return true;
      }
      if (!kIsWeb && Platform.isLinux) {
        final result = await Process.run('xdg-open', [safeUrl]);
        return result.exitCode == 0;
      }
    } catch (e) {
      debugPrint('openExternalUrl error: $e');
    }
    return false;
  }

  /// Downloads the release asset directly to the Downloads folder with live progress.
  final _speed = UpdateMirrorSpeed();

  Future<Map<String, double>> testMirrors(
    AppReleaseAsset asset, {
    bool refresh = false,
  }) {
    final mirrors = asset.urls(DownloadSource.auto)..remove(asset.downloadUrl);
    return _speed.test(mirrors, asset.size, refresh: refresh);
  }

  Future<String?> downloadAsset(
    AppReleaseAsset asset, {
    DownloadSource source = DownloadSource.auto,
    void Function(String host)? onAttempt,
    void Function(int received, int total)? onProgress,
  }) async {
    Directory baseDir;
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final dlDirs = await getExternalStorageDirectories(
          type: StorageDirectory.downloads,
        );
        baseDir = (dlDirs != null && dlDirs.isNotEmpty)
            ? dlDirs.first
            : (await getExternalStorageDirectory()) ??
                  await getApplicationSupportDirectory();
      } else {
        baseDir =
            (await getDownloadsDirectory()) ??
            await getApplicationDocumentsDirectory();
      }
    } catch (_) {
      baseDir = !kIsWeb && Platform.isAndroid
          ? await getApplicationSupportDirectory()
          : await getApplicationDocumentsDirectory();
    }

    final targetDir = Directory(
      '${baseDir.path}${Platform.pathSeparator}MikazsukiPlaylistUpdates',
    );
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    var urls = asset.urls(source);
    if (urls.isEmpty) return null;
    if (source == DownloadSource.auto) {
      final speeds = await testMirrors(asset);
      urls = [...UpdateMirrorSpeed.ranked(speeds), asset.downloadUrl];
    }
    // A portable copy may itself be running from a previous download folder.
    final portable = asset.isAppImage;
    final destination = portable
        ? await targetDir.createTemp('Lunote-')
        : targetDir;
    final filePath =
        '${destination.path}${Platform.pathSeparator}${asset.name}';

    final part = File(
      '$filePath.${DateTime.now().microsecondsSinceEpoch}.part',
    );

    final downloader = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 30),
      ),
    );

    try {
      for (final url in urls) {
        try {
          final host = Uri.parse(url).host;
          onAttempt?.call(host);
          Future<void> runDownload() => downloader.download(
            url,
            part.path,
            onReceiveProgress: onProgress,
          );
          if (isSystemProxyPreferredHost(host)) {
            await DirectNetworkService().withSystemRouting(runDownload);
          } else {
            await runDownload();
          }
          if (await asset.verify(part)) {
            await part.rename(filePath);
            return filePath;
          }
        } catch (e) {
          debugPrint('downloadAsset failed on $url: $e');
        }
      }
      return null;
    } finally {
      downloader.close();
      if (await part.exists()) await part.delete();
      if (portable && !await File(filePath).exists()) {
        await destination.delete();
      }
    }
  }

  Future<void> _exitForWindowsUpdate() async {
    try {
      final handler = MikazsukiMusicHandler();
      await Future.wait([
        DesktopLyricsService().flushPosition(),
        handler.flushPlaybackSession(),
        handler.flushScrobbleBeforeExit(),
      ]).timeout(const Duration(seconds: 2));
    } catch (_) {
      // A failed playback report must not leave the executable locked.
    }
    await WindowsPreferences.flush();
    try {
      await quitTray().timeout(const Duration(seconds: 2));
    } catch (_) {
      exit(0);
    }
    await Future<void>.delayed(const Duration(seconds: 3));
    exit(0);
  }

  /// Hands a downloaded package to the platform installer.
  /// Returns a status key: 'launched', 'need_permission', 'windows_restarting', or 'failed'.
  Future<String> installDownloadedUpdate(String filePath) async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final res = await _updaterChannel.invokeMethod<String>(
          UpdaterChannel.installApk,
          {'path': filePath},
        );
        return res ?? 'failed';
      }
      if (!kIsWeb && Platform.isWindows) {
        final lower = filePath.toLowerCase();
        if (lower.endsWith('.zip')) {
          final exePath = Platform.resolvedExecutable;
          final appDir = File(exePath).parent.path;
          final tempDir = await getTemporaryDirectory();
          final scriptFile = File(
            '${tempDir.path}${Platform.pathSeparator}mikazsuki_apply_update_$pid.ps1',
          );
          await scriptFile.writeAsString(
            buildWindowsZipUpdateScript(
              processId: pid,
              zipPath: filePath,
              appDir: appDir,
              exePath: exePath,
            ),
          );
          await Process.start('powershell.exe', [
            '-NoProfile',
            '-ExecutionPolicy',
            'Bypass',
            '-WindowStyle',
            'Hidden',
            '-File',
            scriptFile.path,
          ], mode: ProcessStartMode.detached);
          unawaited(_exitForWindowsUpdate());
          return 'windows_restarting';
        }
        if (lower.endsWith('.exe')) {
          await Process.start(
            filePath,
            const [],
            mode: ProcessStartMode.detached,
          );
          unawaited(_exitForWindowsUpdate());
          return 'launched';
        }
        await Process.run('explorer.exe', ['/select,', filePath]);
        return 'launched';
      }
      if (!kIsWeb &&
          Platform.isLinux &&
          (filePath.endsWith('.deb') || filePath.endsWith('.rpm'))) {
        final result = await Process.run('xdg-open', [filePath]);
        return result.exitCode == 0 ? 'launched' : 'failed';
      }
      if (!kIsWeb && Platform.isMacOS) {
        await Process.run('open', [filePath]);
        return 'launched';
      }
    } catch (e) {
      debugPrint('installDownloadedUpdate error: $e');
    }
    return 'failed';
  }

  /// Checks for updates once per app session and returns a pending release
  /// that should be presented to the user, or `null` if no prompt is needed.
  Future<AppReleaseInfo?> checkForStartupUpdate() async {
    if (_startupChecked) return null;
    _startupChecked = true;
    await Future.delayed(const Duration(seconds: 4));
    final res = await checkForUpdate();
    if (!res.hasUpdate || res.latest == null) return null;
    final latest = res.latest!;
    if (!latest.requiresForceUpdate) {
      final prefs = await SharedPreferences.getInstance();
      final dismissed = prefs.getString(_prefDismissedVersion);
      if (dismissed == latest.version) return null;
    }
    return latest;
  }

  Future<void> dismissVersion(String version) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefDismissedVersion, version);
  }
}
