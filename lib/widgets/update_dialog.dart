import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:mikazsukis_playlist/common/app_update_service.dart';
import 'package:mikazsukis_playlist/common/linux_update.dart';
import 'package:mikazsukis_playlist/common/update_mirror_speed.dart';

/// Silently checks for updates once per app session and shows the update dialog
/// if a new release should be presented.
Future<void> checkForUpdateSilentlyOnStartup(BuildContext context) async {
  final latest = await AppUpdateService().checkForStartupUpdate();
  if (latest == null || !context.mounted) return;
  await showUpdateDialog(
    context,
    latest,
    force: latest.requiresForceUpdate,
  );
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
          if (mounted) {
            setState(() {
              _progress = 0;
              _statusMsg = '正在连接 $host';
            });
          }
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
        icon: const Icon(Icons.speed_rounded, size: 18),
        label: Text(_testing ? '正在测速…' : '镜像测速'),
      ),
      if (_message != null)
        Text(_message!, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}
