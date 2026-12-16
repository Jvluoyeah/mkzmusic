import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mikazsukis_playlist/common/skin_model.dart';
import 'package:mikazsukis_playlist/common/skin_service.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:path/path.dart' as p;

class SkinSection extends ConsumerStatefulWidget {
  const SkinSection({super.key});

  @override
  ConsumerState<SkinSection> createState() => _SkinSectionState();
}

class _SkinSectionState extends ConsumerState<SkinSection> {
  bool _busy = false;

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _selectSkin(PlayerSkin skin) async {
    await ref.read(skinProvider.notifier).selectSkin(skin.id);
    if (skin.preferredMode != null) {
      await ref
          .read(appearanceProvider.notifier)
          .setThemeMode(skin.preferredMode!);
    }
  }

  Future<void> _importFile() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.platform.pickFiles(
        dialogTitle: '选择皮肤配置文件',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      final path = picked?.files.single.path;
      if (path == null) return;
      final result = await ref
          .read(skinProvider.notifier)
          .importSkinFile(File(path));
      if (result.ok) {
        _toast('已导入并应用皮肤「${result.skin!.name}」');
      } else {
        _toast(result.error ?? '导入皮肤失败，请检查文件格式');
      }
    } catch (_) {
      _toast('无法读取所选皮肤文件');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importFolder() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final dirPath = await FilePicker.platform.getDirectoryPath(
        dialogTitle: '选择包含 skin.json 的皮肤文件夹',
      );
      if (dirPath == null) return;
      final result = await ref
          .read(skinProvider.notifier)
          .importSkinFolder(Directory(dirPath));
      if (result.ok) {
        _toast('已导入并应用皮肤「${result.skin!.name}」');
      } else {
        _toast(result.error ?? '导入皮肤文件夹失败');
      }
    } catch (_) {
      _toast('无法读取所选文件夹');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportTemplate() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final appearance = ref.read(appearanceProvider);
      final template = SkinNotifier.buildTemplateFromAppearance(appearance);
      final dirPath = ref.read(skinProvider).skinsDirectoryPath;
      String? targetPath;
      if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
        targetPath = await FilePicker.platform.saveFile(
          dialogTitle: '导出皮肤模板',
          fileName: 'skin.json',
          type: FileType.custom,
          allowedExtensions: const ['json'],
        );
      }
      if (targetPath == null && dirPath != null) {
        final folder = Directory(p.join(dirPath, 'my-custom-skin'));
        await folder.create(recursive: true);
        targetPath = p.join(folder.path, 'skin.json');
      }
      if (targetPath == null) return;
      await File(targetPath).writeAsString(template.toPrettyJson());
      await ref.read(skinProvider.notifier).reload();
      _toast('已导出皮肤模板至：$targetPath');
    } catch (_) {
      _toast('导出皮肤模板失败，请检查目录写入权限');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSkinsFolder() async {
    final dirPath = ref.read(skinProvider).skinsDirectoryPath;
    if (dirPath == null) return;
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [dirPath]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [dirPath]);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [dirPath]);
      }
    } catch (_) {
      _toast('皮肤目录：$dirPath');
    }
  }

  Future<void> _confirmDelete(PlayerSkin skin) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除自定义皮肤'),
        content: Text('确定要移除「${skin.name}」吗？移除后可重新导入。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(skinProvider.notifier).deleteSkin(skin.id);
      _toast('已删除皮肤「${skin.name}」');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final skinState = ref.watch(skinProvider);
    final isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '皮肤中心',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '切换内置风格或导入自制皮肤包，不影响任何播放与同步功能',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '重新扫描本地皮肤',
                  onPressed: _busy
                      ? null
                      : () async {
                          await ref.read(skinProvider.notifier).reload();
                          _toast('已重新扫描本地皮肤');
                        },
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final cardWidth = constraints.maxWidth >= 560
                    ? (constraints.maxWidth - 20) / 3
                    : constraints.maxWidth >= 340
                    ? (constraints.maxWidth - 10) / 2
                    : constraints.maxWidth;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: skinState.skins.map((skin) {
                    final selected = skin.id == skinState.activeSkinId;
                    final swatches = skin.previewSwatches(brightness);
                    return SizedBox(
                      width: cardWidth,
                      height: 108,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _selectSkin(skin),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: selected
                                ? cs.primaryContainer.withValues(alpha: 0.45)
                                : cs.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected
                                  ? cs.primary
                                  : cs.outlineVariant.withAlpha(110),
                              width: selected ? 1.8 : 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                height: 20,
                                child: Row(
                                  children: [
                                    for (final color in swatches)
                                      Container(
                                        width: 14,
                                        height: 14,
                                        margin: const EdgeInsets.only(right: 5),
                                        decoration: BoxDecoration(
                                          color: color,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: cs.outlineVariant.withAlpha(
                                              130,
                                            ),
                                            width: 0.8,
                                          ),
                                        ),
                                      ),
                                    const Spacer(),
                                    if (!skin.builtIn)
                                      InkWell(
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        onTap: () => _confirmDelete(skin),
                                        child: Padding(
                                          padding: const EdgeInsets.all(2),
                                          child: Icon(
                                            Icons.delete_outline_rounded,
                                            size: 16,
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      )
                                    else if (selected)
                                      Icon(
                                        Icons.check_circle_rounded,
                                        size: 17,
                                        color: cs.primary,
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                skin.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Expanded(
                                child: Text(
                                  skin.description.isNotEmpty
                                      ? skin.description
                                      : '${skin.author} · v${skin.version}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    height: 1.35,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _importFile,
                  icon: const Icon(Icons.file_open_outlined, size: 17),
                  label: const Text('导入皮肤文件'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _importFolder,
                  icon: const Icon(Icons.folder_open_outlined, size: 17),
                  label: const Text('导入皮肤文件夹'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _exportTemplate,
                  icon: const Icon(Icons.download_outlined, size: 17),
                  label: const Text('导出皮肤模板'),
                ),
                if (isDesktop && skinState.skinsDirectoryPath != null)
                  TextButton.icon(
                    onPressed: _busy ? null : _openSkinsFolder,
                    icon: const Icon(Icons.launch_rounded, size: 16),
                    label: const Text('打开皮肤目录'),
                  ),
              ],
            ),
            if (skinState.warnings.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cs.errorContainer.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '已跳过 ${skinState.warnings.length} 个无效皮肤：${skinState.warnings.first.sourceName}（${skinState.warnings.first.reason}）',
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onErrorContainer,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
