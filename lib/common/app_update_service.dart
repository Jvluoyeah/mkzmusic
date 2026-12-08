import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppReleaseAsset {
  final String name;
  final String downloadUrl;
  final int size;

  const AppReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.size,
  });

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

  /// Picks the best installer/package asset for the current OS.
  AppReleaseAsset? get matchingPlatformAsset {
    if (assets.isEmpty) return null;
    if (!kIsWeb && Platform.isAndroid) {
      return _firstWhereOrNull((a) => a.name.toLowerCase().endsWith('.apk'));
    }
    if (!kIsWeb && Platform.isWindows) {
      return _firstWhereOrNull(
            (a) =>
                a.name.toLowerCase().contains('windows') &&
                (a.name.toLowerCase().endsWith('.zip') ||
                    a.name.toLowerCase().endsWith('.exe')),
          ) ??
          _firstWhereOrNull((a) => a.name.toLowerCase().endsWith('.exe'));
    }
    if (!kIsWeb && Platform.isMacOS) {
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

  const UpdateCheckResult({
    required this.hasUpdate,
    this.latest,
    this.error,
  });
}

class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService _instance = AppUpdateService._();
  factory AppUpdateService() => _instance;

  /// Keep in sync with pubspec.yaml version (major.minor.patch).
  static const String currentVersion = '1.1.2';
  static const MethodChannel _updaterChannel =
      MethodChannel('com.mikazsuki.playlist/updater');
  static const String releasePageUrl = 'https://music.mikazsuki.top';
  static const String fallbackReleasePageUrl = 'https://mikazsuki.top/music/';
  static const String githubReleasesWebUrl =
      'https://github.com/Jvluoyeah/bujuan/releases';
  static const String _prefDismissedVersion = 'update_dismissed_version';

  static const List<String> _releaseEndpoints = [
    'https://music.mikazsuki.top/api/releases',
    'https://mikazsuki.top/music/api/releases',
    'https://api.github.com/repos/Jvluoyeah/bujuan/releases?per_page=10',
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
    final rParts = normalizeVersion(remote)
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
    final lParts = normalizeVersion(local)
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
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
        final response = await _dio.get<dynamic>(endpoint);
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
    return const UpdateCheckResult(
      hasUpdate: false,
      error: '暂时无法连接更新服务，请稍后重试',
    );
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

    // Prefer the highest semantic versioned release (skip drafts & non-semver "latest" rolling tag if a semver tag exists)
    AppReleaseInfo? bestSemver;
    AppReleaseInfo? fallbackRelease;

    for (final raw in list) {
      if (raw['draft'] == true) continue;
      final tag = (raw['tag_name'] ?? '').toString().trim();
      if (tag.isEmpty) continue;
      final version = normalizeVersion(tag);
      final assetsRaw = raw['assets'] as List? ?? const [];
      final assets = assetsRaw.whereType<Map>().map((a) {
        return AppReleaseAsset(
          name: (a['name'] ?? '').toString(),
          downloadUrl: (a['browser_download_url'] ?? '').toString(),
          size: (a['size'] as num?)?.toInt() ?? 0,
        );
      }).where((a) => a.downloadUrl.isNotEmpty).toList();

      final info = AppReleaseInfo(
        tagName: tag,
        version: version,
        title: (raw['name'] ?? tag).toString().trim(),
        changelog: (raw['body'] ?? '').toString().trim(),
        htmlUrl: (raw['html_url'] ?? releasePageUrl).toString(),
        publishedAt: DateTime.tryParse((raw['published_at'] ?? '').toString()),
        assets: assets,
      );

      final isSemver = RegExp(r'^\d+\.\d+(\.\d+)?$').hasMatch(version);
      if (isSemver) {
        if (bestSemver == null || isNewerVersion(info.version, bestSemver.version)) {
          bestSemver = info;
        }
      } else {
        fallbackRelease ??= info;
      }
    }

    return bestSemver ?? fallbackRelease;
  }

  /// Opens a URL in the system browser on desktop & Android.
  Future<bool> openExternalUrl(String url) async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final ok = await _updaterChannel.invokeMethod<bool>(
          'openUrl',
          {'url': url},
        );
        return ok == true;
      }
      if (!kIsWeb && Platform.isWindows) {
        await Process.run('cmd', ['/c', 'start', '', url]);
        return true;
      }
      if (!kIsWeb && Platform.isMacOS) {
        await Process.run('open', [url]);
        return true;
      }
      if (!kIsWeb && Platform.isLinux) {
        await Process.run('xdg-open', [url]);
        return true;
      }
    } catch (e) {
      debugPrint('openExternalUrl error: $e');
    }
    return false;
  }

  /// Downloads the release asset directly to the Downloads folder with live progress.
  Future<String?> downloadAsset(
    AppReleaseAsset asset, {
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
                await getApplicationDocumentsDirectory();
      } else {
        baseDir = (await getDownloadsDirectory()) ??
            await getApplicationDocumentsDirectory();
      }
    } catch (_) {
      baseDir = await getApplicationDocumentsDirectory();
    }

    final targetDir = Directory(
      '${baseDir.path}${Platform.pathSeparator}MikazsukiPlaylistUpdates',
    );
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    final filePath = '${targetDir.path}${Platform.pathSeparator}${asset.name}';

    // Try HK mirror proxy first for fast downloads in China, then direct GitHub URL
    final urls = [
      if (asset.downloadUrl.contains('/releases/download/'))
        'https://music.mikazsuki.top/gh-dl/${asset.downloadUrl.split('/releases/download/').last}',
      if (asset.downloadUrl.contains('/releases/download/'))
        'https://mikazsuki.top/music/gh-dl/${asset.downloadUrl.split('/releases/download/').last}',
      asset.downloadUrl,
    ];

    final downloader = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(minutes: 5),
      ),
    );

    for (final url in urls) {
      try {
        await downloader.download(
          url,
          filePath,
          onReceiveProgress: onProgress,
        );
        final f = File(filePath);
        if (await f.exists() && await f.length() > 10240) {
          return filePath;
        }
      } catch (e) {
        debugPrint('downloadAsset failed on $url: $e');
      }
    }
    return null;
  }

  /// Installs a downloaded update package directly on Android, Windows, or macOS.
  /// Returns a status key: 'launched', 'need_permission', 'windows_restarting', or 'failed'.
  Future<String> installDownloadedUpdate(String filePath) async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final res = await _updaterChannel.invokeMethod<String>(
          'installApk',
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
            '${tempDir.path}${Platform.pathSeparator}mikazsuki_apply_update.ps1',
          );
          final escapedZip = filePath.replaceAll("'", "''");
          final escapedAppDir = appDir.replaceAll("'", "''");
          final escapedExe = exePath.replaceAll("'", "''");
          await scriptFile.writeAsString(
            '''
\$ErrorActionPreference = 'SilentlyContinue'
Start-Sleep -Milliseconds 700
Wait-Process -Id $pid -Timeout 10 -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 400
Expand-Archive -Path '$escapedZip' -DestinationPath '$escapedAppDir' -Force
Start-Process -FilePath '$escapedExe'
''',
          );
          await Process.start(
            'powershell.exe',
            [
              '-NoProfile',
              '-ExecutionPolicy',
              'Bypass',
              '-WindowStyle',
              'Hidden',
              '-File',
              scriptFile.path,
            ],
            mode: ProcessStartMode.detached,
          );
          Future.delayed(const Duration(milliseconds: 300), () => exit(0));
          return 'windows_restarting';
        }
        if (lower.endsWith('.exe')) {
          await Process.start(filePath, const [], mode: ProcessStartMode.detached);
          return 'launched';
        }
        await Process.run('explorer.exe', ['/select,', filePath]);
        return 'launched';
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

  Future<void> openDownloadedFile(String filePath) async {
    await installDownloadedUpdate(filePath);
  }

  /// Silently checks for updates once per app session and shows dialog if a new version exists.
  Future<void> checkSilentlyOnStartup(BuildContext context) async {
    if (_startupChecked) return;
    _startupChecked = true;
    await Future.delayed(const Duration(seconds: 4));
    final res = await checkForUpdate();
    if (!res.hasUpdate || res.latest == null) return;
    final prefs = await SharedPreferences.getInstance();
    final dismissed = prefs.getString(_prefDismissedVersion);
    if (dismissed == res.latest!.version) return;
    if (context.mounted) {
      await showUpdateDialog(context, res.latest!);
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
  AppReleaseInfo release,
) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => _UpdateDialog(release: release),
  );
}

class _UpdateDialog extends StatefulWidget {
  final AppReleaseInfo release;

  const _UpdateDialog({required this.release});

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _downloading = false;
  double _progress = 0;
  String? _statusMsg;
  String? _savedPath;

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
          _statusMsg = '未能自动拉起安装，请重试或前往发布页下载';
      }
    });
  }

  Future<void> _startDownloadAndInstall(AppReleaseAsset asset) async {
    if (_savedPath != null && File(_savedPath!).existsSync()) {
      await _triggerInstall(_savedPath!);
      return;
    }
    setState(() {
      _downloading = true;
      _progress = 0;
      _statusMsg = '正在下载更新...';
    });
    final path = await AppUpdateService().downloadAsset(
      asset,
      onProgress: (received, total) {
        if (!mounted) return;
        setState(() {
          if (total > 0) {
            _progress = (received / total).clamp(0.0, 1.0);
            final pct = (_progress * 100).toStringAsFixed(0);
            _statusMsg = '正在下载更新：$pct%';
          }
        });
      },
    );
    if (!mounted) return;
    if (path == null) {
      setState(() {
        _downloading = false;
        _statusMsg = '下载失败，请检查网络或前往发布页下载';
      });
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
    final notes = widget.release.changelog.isNotEmpty
        ? widget.release.changelog
        : '包含体验优化与问题修复，推荐更新到最新版本。';
    final downloadedReady =
        _savedPath != null && File(_savedPath!).existsSync();

    return AlertDialog(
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
                  '发现新版本 v${widget.release.version}',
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
        TextButton(
          onPressed: _downloading
              ? null
              : () async {
                  await AppUpdateService().dismissVersion(widget.release.version);
                  if (context.mounted) Navigator.of(context).pop();
                },
          child: const Text('稍后再说'),
        ),
        if (asset == null)
          FilledButton(
            onPressed: () async {
              final opened = await AppUpdateService()
                  .openExternalUrl(AppUpdateService.releasePageUrl);
              if (!opened) {
                await Clipboard.setData(
                  const ClipboardData(text: AppUpdateService.releasePageUrl),
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('已复制发布页地址：https://music.mikazsuki.top'),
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
            onPressed:
                _downloading ? null : () => _startDownloadAndInstall(asset),
            icon: Icon(
              downloadedReady
                  ? Icons.install_mobile_rounded
                  : Icons.download_rounded,
              size: 18,
            ),
            label: Text(
              downloadedReady
                  ? '立即安装'
                  : (asset.formattedSize.isNotEmpty
                      ? '下载并安装 (${asset.formattedSize})'
                      : '下载并安装'),
            ),
          ),
      ],
    );
  }
}
