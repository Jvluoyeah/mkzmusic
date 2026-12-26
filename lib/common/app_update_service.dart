import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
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
    if (!downloadUrl.startsWith(prefix) || !RegExp(r'^[\w.-]+$').hasMatch(name))
      return [];
    final path = downloadUrl.substring(prefix.length);
    final parts = path.split('/');
    if (parts.length != 2 ||
        parts.last != name ||
        !RegExp(
          r'^v?\d+\.\d+(\.\d+)?(\+\d+)?$',
          caseSensitive: false,
        ).hasMatch(parts.first))
      return [];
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

  /// User-facing changelog with internal HTML comment directives stripped.
  String get displayChangelog => changelog
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '')
      .trim();

  /// Picks the best installer/package asset for the current OS.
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
    return matchAssetForPlatform(
      isAndroid: !kIsWeb && Platform.isAndroid,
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

  @visibleForTesting
  AppReleaseAsset? matchAssetForPlatform({
    bool isAndroid = false,
    bool isWindows = false,
    bool preferWindowsInstaller = false,
    bool isLinuxX64 = false,
    LinuxPackage linuxPackage = LinuxPackage.deb,
    bool isMacOS = false,
  }) {
    if (assets.isEmpty) return null;
    if (isAndroid) {
      return _firstWhereOrNull((a) => a.name.toLowerCase().endsWith('.apk'));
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
  static const String currentVersion = '1.3.5';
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

  /// Silently checks for updates once per app session and shows dialog if a new version exists.
  Future<void> checkSilentlyOnStartup(BuildContext context) async {
    if (_startupChecked) return;
    _startupChecked = true;
    await Future.delayed(const Duration(seconds: 4));
    final res = await checkForUpdate();
    if (!res.hasUpdate || res.latest == null) return;
    final mandatory = res.latest!.requiresForceUpdate;
    if (!mandatory) {
      final prefs = await SharedPreferences.getInstance();
      final dismissed = prefs.getString(_prefDismissedVersion);
      if (dismissed == res.latest!.version) return;
    }
    if (context.mounted) {
      await showUpdateDialog(context, res.latest!, force: mandatory);
    }
  }

  Future<void> dismissVersion(String version) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefDismissedVersion, version);
  }
}

/// Presents a clean Material 3 update dialog with changelog & one-click download.
Future<void> showUpdateDialog(
  BuildContext context,
  AppReleaseInfo release, {
  bool force = false,
}) async {
  final source = await DownloadSource.load();
  if (!context.mounted) return;
  final mandatory = force || release.requiresForceUpdate;
  await showDialog<void>(
    context: context,
    barrierDismissible: !mandatory,
    builder: (ctx) => _UpdateDialog(
      release: release,
      initialSource: source,
      force: mandatory,
    ),
  );
}

class _UpdateDialog extends StatefulWidget {
  final AppReleaseInfo release;

  final DownloadSource initialSource;
  final bool force;
  const _UpdateDialog({
    required this.release,
    required this.initialSource,
    this.force = false,
  });

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  late DownloadSource _source = widget.initialSource;
  bool _downloading = false;
  double _progress = 0;
  String? _statusMsg;
  String? _savedPath;
  bool _portableUpdated = false;

  Future<void> _finishPortableUpdate(AppReleaseAsset asset, String path) async {
    final replaced =
        (asset.digest?.isNotEmpty ?? false) &&
        await updateRunningAppImage(File(path), asset.verify);
    if (!mounted) return;
    setState(() {
      _downloading = false;
      _portableUpdated = replaced;
      _savedPath = replaced ? null : path;
      _statusMsg = replaced
          ? '已更新，请退出后重新打开月律。'
          : '新版已保存到 $path。请退出月律，用新文件替换旧版，并在文件属性中允许执行。';
    });
  }

  Future<void> _triggerInstall(String path) async {
    setState(() => _statusMsg = '正在启动安装程序...');
    final res = await AppUpdateService().installDownloadedUpdate(path);
    if (!mounted) return;
    setState(() {
      switch (res) {
        case 'launched':
          _statusMsg = '已调起系统安装程序，请按提示完成更新';
          break;
        case 'windows_restarting':
          _statusMsg = '正在解压并自动重启完成更新...';
          break;
        case 'need_permission':
          _statusMsg = '请在系统设置中开启「允许安装未知应用」，返回后点击「立即安装」';
          break;
        default:
          _statusMsg = Platform.isLinux
              ? '未能打开安装程序，请手动安装 $path'
              : '未能自动拉起安装，请重试或前往发布页下载';
      }
    });
  }

  Future<void> _startDownloadAndInstall(AppReleaseAsset asset) async {
    if (_savedPath != null && File(_savedPath!).existsSync()) {
      if (asset.isAppImage) {
        await AppUpdateService().openExternalUrl(
          File(_savedPath!).parent.uri.toString(),
        );
        return;
      }
      await _triggerInstall(_savedPath!);
      return;
    }
    setState(() {
      _downloading = true;
      _progress = 0;
      _statusMsg = _source == DownloadSource.auto ? '正在选择最快的镜像…' : '正在下载更新…';
    });
    String host = '';
    String? path;
    try {
      path = await AppUpdateService().downloadAsset(
        asset,
        source: _source,
        onAttempt: (value) {
          host = value;
          if (mounted)
            setState(() {
              _progress = 0;
              _statusMsg = '正在连接 $host';
            });
        },
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            if (total > 0) {
              _progress = (received / total).clamp(0.0, 1.0);
              final pct = (_progress * 100).toStringAsFixed(0);
              _statusMsg = '$host · $pct%';
            }
          });
        },
      );
    } catch (e) {
      debugPrint('Update download failed: $e');
    }
    if (!mounted) return;
    if (path == null) {
      setState(() {
        _downloading = false;
        _statusMsg = '下载或校验失败，请切换下载源重试';
      });
      return;
    }
    if (asset.isAppImage) {
      await _finishPortableUpdate(asset, path);
      return;
    }
    setState(() {
      _downloading = false;
      _savedPath = path;
      _statusMsg = '下载完成，正在拉起安装...';
    });
    await _triggerInstall(path);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final asset = widget.release.matchingPlatformAsset;
    final portable = asset?.isAppImage ?? false;
    final downloadLabel = portable ? '下载并更新' : '下载并安装';
    final releasePage =
        !kIsWeb && Platform.isLinux && LinuxPackage.current != LinuxPackage.deb
        ? AppUpdateService.githubReleasesWebUrl
        : AppUpdateService.releasePageUrl;
    final notes = widget.release.displayChangelog.isNotEmpty
        ? widget.release.displayChangelog
        : '包含体验优化与问题修复，推荐更新到最新版本。';
    final downloadedReady =
        _savedPath != null && File(_savedPath!).existsSync();

    return PopScope(
      canPop: !widget.force || _portableUpdated,
      child: AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: cs.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.system_update_rounded,
              color: cs.onPrimaryContainer,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.force
                      ? '请升级至新版本 v${widget.release.version}'
                      : '发现新版本 v${widget.release.version}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
                Text(
                  '当前版本 v${AppUpdateService.currentVersion}',
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              constraints: const BoxConstraints(maxHeight: 200),
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(16),
              ),
              child: SingleChildScrollView(
                child: Text(
                  notes,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.55,
                    color: cs.onSurface,
                  ),
                ),
              ),
            ),
            if (asset != null && !downloadedReady && !_portableUpdated) ...[
              const SizedBox(height: 16),
              DownloadSourcePicker(
                asset: asset,
                source: _source,
                onChanged: _downloading
                    ? null
                    : (v) {
                        setState(() {
                          _source = v;
                          _statusMsg = null;
                        });
                      },
              ),
            ],
            if (_downloading) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: _progress > 0 ? _progress : null,
                  minHeight: 6,
                ),
              ),
            ],
            if (_statusMsg != null) ...[
              const SizedBox(height: 10),
              Text(
                _statusMsg!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: downloadedReady ? cs.primary : cs.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (!_portableUpdated && !widget.force)
          TextButton(
            onPressed: _downloading
                ? null
                : () async {
                    await AppUpdateService().dismissVersion(
                      widget.release.version,
                    );
                    if (context.mounted) Navigator.of(context).pop();
                  },
            child: const Text('稍后再说'),
          ),
        if (_portableUpdated)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          )
        else if (asset == null)
          FilledButton(
            onPressed: () async {
              final opened = await AppUpdateService().openExternalUrl(
                releasePage,
              );
              if (!opened) {
                await Clipboard.setData(ClipboardData(text: releasePage));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('已复制发布页地址：$releasePage'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              }
            },
            child: const Text('前往发布页'),
          )
        else
          FilledButton.icon(
            onPressed: _downloading
                ? null
                : () => _startDownloadAndInstall(asset),
            icon: Icon(
              downloadedReady
                  ? Icons.install_mobile_rounded
                  : Icons.download_rounded,
              size: 18,
            ),
            label: Text(
              downloadedReady
                  ? (portable ? '打开文件夹' : '立即安装')
                  : (asset.formattedSize.isNotEmpty
                        ? '$downloadLabel (${asset.formattedSize})'
                        : downloadLabel),
            ),
          ),
      ],
      ),
    );
  }
}

class DownloadSourcePicker extends StatefulWidget {
  const DownloadSourcePicker({
    super.key,
    this.asset,
    required this.source,
    required this.onChanged,
  });
  final DownloadSource source;
  final AppReleaseAsset? asset;
  final ValueChanged<DownloadSource>? onChanged;

  @override
  State<DownloadSourcePicker> createState() => _DownloadSourcePickerState();
}

class _DownloadSourcePickerState extends State<DownloadSourcePicker> {
  bool _testing = false;
  String? _message;
  DownloadSource get source => widget.source;
  ValueChanged<DownloadSource>? get onChanged => widget.onChanged;

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _message = null;
    });
    String message;
    try {
      final service = AppUpdateService();
      final asset =
          widget.asset ??
          (await service.checkForUpdate()).latest?.matchingPlatformAsset;
      if (asset == null) {
        message = '暂时找不到适合此设备的安装包。';
      } else {
        final speeds = await service.testMirrors(asset, refresh: true);
        final ranked = UpdateMirrorSpeed.ranked(speeds);
        message = ranked
            .map((url) {
              final speed = speeds[url]!;
              final rate = speed <= 0
                  ? '未测得速度'
                  : speed >= 1048576
                  ? '${(speed / 1048576).toStringAsFixed(2)} MB/s'
                  : '${(speed / 1024).round()} KB/s';
              final fastest = ranked.first == url && speed > 0;
              final label = DownloadSource.values
                  .firstWhere(
                    (choice) =>
                        choice != DownloadSource.auto &&
                        asset.urls(choice).firstOrNull == url,
                  )
                  .label;
              return '$label  $rate${fastest ? ' · 最快' : ''}';
            })
            .join('\n');
        if (ranked.isEmpty) message = '暂无可用镜像。';
      }
    } catch (_) {
      message = '测速失败，请稍后重试。';
    }
    if (mounted) {
      setState(() {
        _testing = false;
        _message = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      DropdownButtonFormField<DownloadSource>(
        key: ValueKey(source),
        initialValue: source,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: '下载源',
          border: OutlineInputBorder(),
          isDense: true,
        ),
        items: [
          for (final item in DownloadSource.values)
            DropdownMenuItem(value: item, child: Text(item.label)),
        ],
        onChanged: onChanged == null
            ? null
            : (v) {
                if (v == null) return;
                v.save();
                onChanged!(v);
              },
      ),
      const SizedBox(height: 6),
      Text(source.description, style: Theme.of(context).textTheme.bodySmall),
      TextButton.icon(
        onPressed: _testing || onChanged == null ? null : _test,
        icon: const Icon(Icons.speed, size: 18),
        label: Text(_testing ? '正在测速…' : '镜像测速'),
      ),
      if (_message != null)
        Text(_message!, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}
