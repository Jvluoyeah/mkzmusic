import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mikazsukis_playlist/common/skin_model.dart';
import 'package:mikazsukis_playlist/common/skin_service.dart';
import 'package:mikazsukis_playlist/common/skin_store_service.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:path/path.dart' as p;

class SkinSection extends ConsumerStatefulWidget {
  final SkinStoreService? storeService;

  const SkinSection({super.key, this.storeService});

  @override
  ConsumerState<SkinSection> createState() => _SkinSectionState();
}

class _SkinSectionState extends ConsumerState<SkinSection> {
  late final SkinStoreService _store = widget.storeService ?? SkinStoreService();

  bool _busy = false;
  bool _showStore = false;
  bool _loadingStore = false;
  bool _storeLoaded = false;
  String? _storeError;
  List<RemoteSkinItem> _remoteSkins = const [];
  Set<String> _ownedIds = const {};
  String? _downloadingId;

  @override
  void initState() {
    super.initState();
    _refreshOwnedIds();
  }

  Future<void> _refreshOwnedIds() async {
    final ids = await _store.ownedSkinIds();
    if (mounted) setState(() => _ownedIds = ids);
  }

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

  Future<void> _loadStore() async {
    if (_loadingStore) return;
    setState(() {
      _loadingStore = true;
      _storeError = null;
    });
    final res = await _store.fetchCatalog();
    if (!mounted) return;
    setState(() {
      _loadingStore = false;
      _storeLoaded = true;
      _remoteSkins = res.items;
      _storeError = res.error;
    });
  }

  Future<void> _downloadRemoteSkin(RemoteSkinItem item) async {
    if (_downloadingId != null) return;
    setState(() => _downloadingId = item.id);
    try {
      final result = await _store.downloadAndInstall(
        item,
        ref.read(skinProvider.notifier),
      );
      if (!mounted) return;
      if (result.ok && result.skin != null) {
        if (result.skin!.preferredMode != null) {
          await ref
              .read(appearanceProvider.notifier)
              .setThemeMode(result.skin!.preferredMode!);
        }
        _toast('已下载并应用皮肤「${result.skin!.name}」');
        _loadStore();
      } else {
        _toast(result.error ?? '下载皮肤失败，请稍后重试');
      }
    } finally {
      if (mounted) setState(() => _downloadingId = null);
    }
  }

  Future<void> _confirmAndUploadSkin(PlayerSkin skin) async {
    final bgFile = skin.resolveBackgroundFile();
    final bgRel = skin.surface.backgroundImage;
    String bgStatus = '无（纯配色皮肤）';
    if (bgFile != null && bgFile.existsSync()) {
      final kb = (bgFile.lengthSync() / 1024).round();
      bgStatus = '已自动附带（$bgRel，${kb >= 1024 ? '${(kb / 1024).toStringAsFixed(1)} MB' : '$kb KB'}）';
    } else if (bgRel != null) {
      bgStatus = '未找到声明的背景图（$bgRel）';
    }

    final isUpdate = _ownedIds.contains(skin.id);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isUpdate ? '更新线上商店皮肤' : '上传皮肤到线上商店'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('皮肤名称：${skin.name}'),
            const SizedBox(height: 4),
            Text('皮肤标识：${skin.id}'),
            const SizedBox(height: 4),
            Text('作者与版本：${skin.author} · v${skin.version}'),
            const SizedBox(height: 4),
            Text('背景图片：$bgStatus'),
            if (skin.description.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('简介：${skin.description}'),
            ],
            const SizedBox(height: 10),
            Text(
              isUpdate
                  ? '将使用当前设备的作者凭证覆盖线上版本，保留历史下载量。'
                  : '上传后其他用户可在「线上商店」中直接下载使用，同时本设备将自动保存管理凭证用于后续更新或下架。',
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isUpdate ? '确认更新' : '确认上传'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final res = await _store.uploadSkin(skin);
      if (!mounted) return;
      if (res.ok) {
        await _refreshOwnedIds();
        if (!mounted) return;
        setState(() => _showStore = true);
        _toast(res.message);
        await _loadStore();
      } else {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(isUpdate ? '更新未完成' : '上传未完成'),
            content: Text(res.message),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('知道了'),
              ),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateOwnedRemoteSkin(RemoteSkinItem item) async {
    if (_busy) return;
    setState(() => _busy = true);
    PlayerSkin? parsedSkin;
    Directory? tempZipRoot;
    try {
      final picked = await FilePicker.platform.pickFiles(
        dialogTitle: '选择新版皮肤包 (.zip) 或配置文件 (.json)',
        type: FileType.custom,
        allowedExtensions: const ['zip', 'json'],
      );
      final path = picked?.files.single.path;
      if (path == null) return;
      File manifestFile;
      String baseDir;
      if (path.toLowerCase().endsWith('.zip')) {
        final extracted = await SkinNotifier.extractSkinZipToTemp(File(path));
        if (extracted.error != null || extracted.skinDir == null) {
          _toast(extracted.error ?? '无法解析该皮肤压缩包');
          return;
        }
        tempZipRoot = extracted.tempRoot;
        manifestFile = File(p.join(extracted.skinDir!.path, 'skin.json'));
        baseDir = extracted.skinDir!.path;
      } else {
        manifestFile = File(path);
        baseDir = manifestFile.parent.path;
      }

      final parsed = parseSkinJson(
        await manifestFile.readAsString(),
        builtIn: false,
        directoryPath: baseDir,
      );
      if (!parsed.isValid || parsed.skin == null) {
        _toast(parsed.errors.first);
        return;
      }
      if (parsed.skin!.id != item.id) {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('皮肤标识不匹配'),
            content: Text(
              '更新「${item.name}」时，新版配置中的 id 必须保持为「${item.id}」（当前选择的是「${parsed.skin!.id}」）。',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('知道了'),
              ),
            ],
          ),
        );
        return;
      }
      parsedSkin = parsed.skin;
    } catch (_) {
      _toast('无法读取所选皮肤文件');
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }

    try {
      if (parsedSkin != null && mounted) {
        await _confirmAndUploadSkin(parsedSkin);
      }
    } finally {
      if (tempZipRoot != null && tempZipRoot.existsSync()) {
        try {
          await tempZipRoot.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  Future<void> _confirmDeleteRemoteSkin(RemoteSkinItem item) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('下架线上皮肤'),
        content: Text(
          '确定要从线上皮肤商店永久下架「${item.name}」吗？下架后其他用户将无法在商店搜索或下载该皮肤（不影响你本地已安装的副本）。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认下架'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final res = await _store.deleteRemoteSkin(item.id);
      if (!mounted) return;
      if (res.ok) {
        await _refreshOwnedIds();
        _toast(res.message);
        await _loadStore();
      } else {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('下架未完成'),
            content: Text(res.message),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('知道了'),
              ),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickAndUploadSkin() async {
    if (_busy) return;
    final userSkins = ref
        .read(skinProvider)
        .skins
        .where((s) => !s.builtIn)
        .toList(growable: false);

    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('选择要上传的皮肤'),
        children: [
          for (final s in userSkins)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, s.id),
              child: Row(
                children: [
                  Icon(
                    s.resolveBackgroundFile() != null
                        ? Icons.wallpaper_rounded
                        : Icons.palette_outlined,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${s.name} (v${s.version})${s.resolveBackgroundFile() != null ? ' · 含背景图' : ''}',
                    ),
                  ),
                ],
              ),
            ),
          if (userSkins.isNotEmpty) const Divider(),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, '__pick_package__'),
            child: const Row(
              children: [
                Icon(Icons.folder_zip_outlined, size: 18),
                SizedBox(width: 10),
                Expanded(child: Text('选择皮肤包或配置文件（.zip / .json）...')),
              ],
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, '__pick_folder__'),
            child: const Row(
              children: [
                Icon(Icons.folder_open_outlined, size: 18),
                SizedBox(width: 10),
                Expanded(child: Text('选择本地皮肤文件夹...')),
              ],
            ),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;

    if (choice != '__pick_package__' && choice != '__pick_folder__') {
      final target = userSkins.firstWhere((s) => s.id == choice);
      await _confirmAndUploadSkin(target);
      return;
    }

    setState(() => _busy = true);
    PlayerSkin? parsedSkin;
    Directory? tempZipRoot;
    try {
      File? manifestFile;
      String? baseDir;
      if (choice == '__pick_folder__') {
        final dirPath = await FilePicker.platform.getDirectoryPath(
          dialogTitle: '选择包含 skin.json 与背景图的皮肤文件夹',
        );
        if (dirPath == null) return;
        final candidate = File(p.join(dirPath, 'skin.json'));
        if (!candidate.existsSync()) {
          _toast('所选文件夹中缺少 skin.json 配置文件');
          return;
        }
        manifestFile = candidate;
        baseDir = dirPath;
      } else {
        final picked = await FilePicker.platform.pickFiles(
          dialogTitle: '选择皮肤压缩包 (.zip) 或配置文件 (.json)',
          type: FileType.custom,
          allowedExtensions: const ['zip', 'json'],
        );
        final path = picked?.files.single.path;
        if (path == null) return;
        if (path.toLowerCase().endsWith('.zip')) {
          final extracted = await SkinNotifier.extractSkinZipToTemp(File(path));
          if (extracted.error != null || extracted.skinDir == null) {
            _toast(extracted.error ?? '无法解析该皮肤压缩包');
            return;
          }
          tempZipRoot = extracted.tempRoot;
          manifestFile = File(p.join(extracted.skinDir!.path, 'skin.json'));
          baseDir = extracted.skinDir!.path;
        } else {
          manifestFile = File(path);
          baseDir = manifestFile.parent.path;
        }
      }

      final parsed = parseSkinJson(
        await manifestFile.readAsString(),
        builtIn: false,
        directoryPath: baseDir,
      );
      if (!parsed.isValid || parsed.skin == null) {
        _toast(parsed.errors.first);
        return;
      }
      parsedSkin = parsed.skin;
    } catch (_) {
      _toast('无法读取所选皮肤文件');
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }

    try {
      if (parsedSkin != null && mounted) {
        await _confirmAndUploadSkin(parsedSkin);
      }
    } finally {
      if (tempZipRoot != null && tempZipRoot.existsSync()) {
        try {
          await tempZipRoot.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  Future<void> _importFile() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.platform.pickFiles(
        dialogTitle: '选择皮肤压缩包 (.zip) 或配置文件 (.json)',
        type: FileType.custom,
        allowedExtensions: const ['zip', 'json'],
      );
      final path = picked?.files.single.path;
      if (path == null) return;
      final notifier = ref.read(skinProvider.notifier);
      final result = path.toLowerCase().endsWith('.zip')
          ? await notifier.importSkinZip(File(path))
          : await notifier.importSkinFile(File(path));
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
      if (!kIsWeb &&
          (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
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
        content: Text('确定要移除「${skin.name}」吗？移除后可重新导入或从商店下载。'),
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
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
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
                      '切换内置风格、浏览线上商店或上传自制皮肤，不影响播放功能',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: false, label: Text('本地皮肤')),
                        ButtonSegment(value: true, label: Text('线上商店')),
                      ],
                      selected: {_showStore},
                      onSelectionChanged: (sel) {
                        final wantStore = sel.first;
                        setState(() => _showStore = wantStore);
                        if (wantStore && !_storeLoaded) {
                          _loadStore();
                        }
                      },
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: _showStore ? '刷新线上商店' : '重新扫描本地皮肤',
                      onPressed: (_busy || _loadingStore)
                          ? null
                          : () async {
                              if (_showStore) {
                                await _loadStore();
                              } else {
                                await ref.read(skinProvider.notifier).reload();
                                _toast('已重新扫描本地皮肤');
                              }
                            },
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (!_showStore)
              _buildLocalSkinsGrid(context, cs, brightness, skinState)
            else
              _buildOnlineStoreGrid(context, cs, brightness, skinState),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!_showStore) ...[
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : _importFile,
                    icon: const Icon(Icons.folder_zip_outlined, size: 17),
                    label: const Text('导入皮肤包 (.zip/.json)'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _importFolder,
                    icon: const Icon(Icons.folder_open_outlined, size: 17),
                    label: const Text('导入文件夹'),
                  ),
                ],
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _pickAndUploadSkin,
                  icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                  label: const Text('上传皮肤到商店'),
                ),
                if (!_showStore) ...[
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
              ],
            ),
            if (!_showStore && skinState.warnings.isNotEmpty) ...[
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
                  style: TextStyle(fontSize: 12, color: cs.onErrorContainer),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLocalSkinsGrid(
    BuildContext context,
    ColorScheme cs,
    Brightness brightness,
    SkinState skinState,
  ) {
    return LayoutBuilder(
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
                                    color: cs.outlineVariant.withAlpha(130),
                                    width: 0.8,
                                  ),
                                ),
                              ),
                            const Spacer(),
                            if (!skin.builtIn) ...[
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => _confirmAndUploadSkin(skin),
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Tooltip(
                                    message: '上传到线上商店',
                                    child: Icon(
                                      Icons.cloud_upload_outlined,
                                      size: 16,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => _confirmDelete(skin),
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.delete_outline_rounded,
                                    size: 16,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ] else if (selected)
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
    );
  }

  Widget _buildOnlineStoreGrid(
    BuildContext context,
    ColorScheme cs,
    Brightness brightness,
    SkinState skinState,
  ) {
    if (_loadingStore && _remoteSkins.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 10),
              Text('正在加载线上皮肤商店...'),
            ],
          ),
        ),
      );
    }
    if (_storeError != null && _remoteSkins.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Row(
          children: [
            Icon(Icons.cloud_off_rounded, size: 20, color: cs.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _storeError!,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
              ),
            ),
            TextButton(onPressed: _loadStore, child: const Text('重试')),
          ],
        ),
      );
    }
    if (_remoteSkins.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Text(
          '线上商店还没有皮肤，点击下方「上传皮肤到商店」分享你的第一款作品吧。',
          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
        ),
      );
    }

    final installedMap = {for (final s in skinState.skins) s.id: s};

    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = constraints.maxWidth >= 560
            ? (constraints.maxWidth - 20) / 3
            : constraints.maxWidth >= 340
            ? (constraints.maxWidth - 10) / 2
            : constraints.maxWidth;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: _remoteSkins.map((item) {
            final installed = installedMap[item.id];
            final isActive = skinState.activeSkinId == item.id;
            final isOwner = _ownedIds.contains(item.id);
            final hasUpdate =
                installed != null &&
                isNewerSkinVersion(item.version, installed.version);
            final downloading = _downloadingId == item.id;
            final swatches = item.swatchesFor(brightness);

            return SizedBox(
              width: cardWidth,
              height: 132,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isActive
                      ? cs.primaryContainer.withValues(alpha: 0.45)
                      : cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isActive
                        ? cs.primary
                        : cs.outlineVariant.withAlpha(110),
                    width: isActive ? 1.8 : 1,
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
                                  color: cs.outlineVariant.withAlpha(130),
                                  width: 0.8,
                                ),
                              ),
                            ),
                          const Spacer(),
                          if (isOwner) ...[
                            InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: _busy
                                  ? null
                                  : () => _updateOwnedRemoteSkin(item),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Tooltip(
                                  message: '发布新版更新',
                                  child: Icon(
                                    Icons.upgrade_rounded,
                                    size: 16,
                                    color: cs.primary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: _busy
                                  ? null
                                  : () => _confirmDeleteRemoteSkin(item),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Tooltip(
                                  message: '从商店下架',
                                  child: Icon(
                                    Icons.delete_outline_rounded,
                                    size: 15,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (item.hasBackground)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Icon(
                                Icons.wallpaper_rounded,
                                size: 14,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          Icon(
                            Icons.download_rounded,
                            size: 13,
                            color: cs.onSurfaceVariant,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            '${item.downloads}',
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Expanded(
                      child: Text(
                        item.description.isNotEmpty
                            ? item.description
                            : '${item.author} · v${item.version}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${item.author} · v${item.version}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (hasUpdate)
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: downloading
                                ? null
                                : () => _downloadRemoteSkin(item),
                            child: downloading
                                ? const SizedBox(
                                    width: 12,
                                    height: 12,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.8,
                                    ),
                                  )
                                : const Text(
                                    '更新',
                                    style: TextStyle(fontSize: 12),
                                  ),
                          )
                        else if (isActive)
                          Text(
                            '使用中',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: cs.primary,
                            ),
                          )
                        else if (installed != null)
                          TextButton(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => _selectSkin(installed),
                            child: const Text('使用', style: TextStyle(fontSize: 12)),
                          )
                        else
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: downloading
                                ? null
                                : () => _downloadRemoteSkin(item),
                            child: downloading
                                ? const SizedBox(
                                    width: 12,
                                    height: 12,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.8,
                                    ),
                                  )
                                : const Text(
                                    '下载',
                                    style: TextStyle(fontSize: 12),
                                  ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}
