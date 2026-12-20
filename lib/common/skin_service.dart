import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mikazsukis_playlist/common/skin_model.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SkinLoadWarning {
  final String sourceName;
  final String reason;

  const SkinLoadWarning({required this.sourceName, required this.reason});
}

class SkinState {
  final List<PlayerSkin> skins;
  final String activeSkinId;
  final String? skinsDirectoryPath;
  final List<SkinLoadWarning> warnings;

  const SkinState({
    this.skins = kBuiltInSkins,
    this.activeSkinId = kDefaultSkinId,
    this.skinsDirectoryPath,
    this.warnings = const [],
  });

  PlayerSkin get activeSkin {
    for (final skin in skins) {
      if (skin.id == activeSkinId) return skin;
    }
    return kBuiltInSkins.first;
  }

  SkinState copyWith({
    List<PlayerSkin>? skins,
    String? activeSkinId,
    String? skinsDirectoryPath,
    List<SkinLoadWarning>? warnings,
  }) {
    return SkinState(
      skins: skins ?? this.skins,
      activeSkinId: activeSkinId ?? this.activeSkinId,
      skinsDirectoryPath: skinsDirectoryPath ?? this.skinsDirectoryPath,
      warnings: warnings ?? this.warnings,
    );
  }
}

class SkinImportResult {
  final PlayerSkin? skin;
  final String? error;

  const SkinImportResult({this.skin, this.error});

  bool get ok => skin != null && error == null;
}

/// Manages skin discovery, validation, import, export, and active selection.
class SkinNotifier extends Notifier<SkinState> {
  static const String _prefActiveSkin = 'ui_active_skin_id';

  static SharedPreferences? _cachedPrefs;
  static Directory? _skinsDirOverride;
  static SkinState _initialState = const SkinState();

  /// Overrides the skins root directory (used by automated tests).
  @visibleForTesting
  static void setSkinsDirectoryForTest(Directory? dir) {
    _skinsDirOverride = dir;
  }

  static Future<Directory?> _resolveSkinsDirectory() async {
    if (_skinsDirOverride != null) {
      if (!_skinsDirOverride!.existsSync()) {
        await _skinsDirOverride!.create(recursive: true);
      }
      return _skinsDirOverride!;
    }
    if (kIsWeb) return null;
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory(p.join(support.path, 'skins'));
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (e) {
      debugPrint('SkinNotifier resolve dir failed: $e');
      return null;
    }
  }

  static Future<(List<PlayerSkin>, List<SkinLoadWarning>)> _scanDirectory(
    Directory? root,
  ) async {
    final loaded = <PlayerSkin>[...kBuiltInSkins];
    final warnings = <SkinLoadWarning>[];
    if (root == null || !root.existsSync()) {
      return (loaded, warnings);
    }

    final seenIds = loaded.map((s) => s.id).toSet();
    final entries = root.listSync(followLinks: false)
      ..sort((a, b) => a.path.compareTo(b.path));

    for (final entity in entries) {
      File? manifestFile;
      String? skinDir;
      if (entity is Directory) {
        final candidate = File(p.join(entity.path, 'skin.json'));
        if (candidate.existsSync()) {
          manifestFile = candidate;
          skinDir = entity.path;
        }
      } else if (entity is File && entity.path.toLowerCase().endsWith('.json')) {
        manifestFile = entity;
        skinDir = root.path;
      }
      if (manifestFile == null) continue;

      try {
        final raw = await manifestFile.readAsString();
        final parsed = parseSkinJson(raw, builtIn: false, directoryPath: skinDir);
        if (!parsed.isValid || parsed.skin == null) {
          warnings.add(
            SkinLoadWarning(
              sourceName: p.basename(entity.path),
              reason: parsed.errors.first,
            ),
          );
          continue;
        }
        final skin = parsed.skin!;
        if (seenIds.contains(skin.id)) {
          warnings.add(
            SkinLoadWarning(
              sourceName: p.basename(entity.path),
              reason: '皮肤标识 ${skin.id} 与已有皮肤重复',
            ),
          );
          continue;
        }
        seenIds.add(skin.id);
        loaded.add(skin);
      } catch (e) {
        warnings.add(
          SkinLoadWarning(
            sourceName: p.basename(entity.path),
            reason: '无法读取皮肤文件',
          ),
        );
      }
    }

    return (loaded, warnings);
  }

  static Future<void> ensureInitialized() async {
    _cachedPrefs = await SharedPreferences.getInstance();
    final dir = await _resolveSkinsDirectory();
    final (skins, warnings) = await _scanDirectory(dir);
    final savedId = _cachedPrefs?.getString(_prefActiveSkin) ?? kDefaultSkinId;
    final resolvedId = skins.any((s) => s.id == savedId)
        ? savedId
        : kDefaultSkinId;
    _initialState = SkinState(
      skins: skins,
      activeSkinId: resolvedId,
      skinsDirectoryPath: dir?.path,
      warnings: warnings,
    );
  }

  @override
  SkinState build() => _initialState;

  Future<SharedPreferences> _prefs() async {
    return _cachedPrefs ??= await SharedPreferences.getInstance();
  }

  /// Rescans the local skins folder to pick up manual edits immediately.
  Future<void> reload() async {
    final dir = await _resolveSkinsDirectory();
    final (skins, warnings) = await _scanDirectory(dir);
    final currentId = state.activeSkinId;
    final resolvedId = skins.any((s) => s.id == currentId)
        ? currentId
        : kDefaultSkinId;
    state = SkinState(
      skins: skins,
      activeSkinId: resolvedId,
      skinsDirectoryPath: dir?.path,
      warnings: warnings,
    );
    _initialState = state;
    if (resolvedId != currentId) {
      await (await _prefs()).setString(_prefActiveSkin, resolvedId);
    }
  }

  Future<void> selectSkin(String skinId) async {
    final exists = state.skins.any((s) => s.id == skinId);
    final nextId = exists ? skinId : kDefaultSkinId;
    state = state.copyWith(activeSkinId: nextId);
    _initialState = state;
    await ref.read(appearanceProvider.notifier).restoreSkinColors();
    await (await _prefs()).setString(_prefActiveSkin, nextId);
  }

  /// Imports a single `.json` / `.mkzskin.json` manifest file into user skins.
  Future<SkinImportResult> importSkinFile(File file) async {
    if (!file.existsSync()) {
      return const SkinImportResult(error: '找不到所选的皮肤文件');
    }
    final raw = await file.readAsString();
    final parsed = parseSkinJson(raw, builtIn: false);
    if (!parsed.isValid || parsed.skin == null) {
      return SkinImportResult(error: parsed.errors.first);
    }

    final root = await _resolveSkinsDirectory();
    if (root == null) {
      return const SkinImportResult(error: '当前平台不支持本地皮肤目录');
    }

    final skin = parsed.skin!;
    final targetDir = Directory(p.join(root.path, skin.id));
    if (!targetDir.existsSync()) {
      await targetDir.create(recursive: true);
    }
    final targetManifest = File(p.join(targetDir.path, 'skin.json'));
    await targetManifest.writeAsString(skin.toPrettyJson());

    // Copy referenced background image if it sits beside the selected file.
    final bgRel = skin.surface.backgroundImage;
    if (bgRel != null && isSafeSkinRelativePath(bgRel)) {
      final srcAsset = File(p.join(file.parent.path, bgRel));
      if (srcAsset.existsSync()) {
        final dstAsset = File(p.join(targetDir.path, bgRel));
        await dstAsset.parent.create(recursive: true);
        await srcAsset.copy(dstAsset.path);
      }
    }

    await reload();
    await selectSkin(skin.id);
    return SkinImportResult(skin: state.activeSkin);
  }

  /// Safely extracts a `.zip` skin archive into a temporary directory and
  /// returns the folder containing `skin.json` (supporting both root-level
  /// `skin.json` and single-folder archives like `phase-39/skin.json`).
  static Future<({Directory? tempRoot, Directory? skinDir, String? error})>
  extractSkinZipToTemp(File zipFile) async {
    const maxZipBytes = 15 * 1024 * 1024;
    const maxUncompressedBytes = 20 * 1024 * 1024;
    const maxEntries = 64;

    if (!zipFile.existsSync()) {
      return (tempRoot: null, skinDir: null, error: '找不到所选的压缩包文件');
    }
    if (zipFile.lengthSync() > maxZipBytes) {
      return (tempRoot: null, skinDir: null, error: '皮肤压缩包体积过大（请控制在 15 MB 以内）');
    }

    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(await zipFile.readAsBytes());
    } catch (_) {
      return (tempRoot: null, skinDir: null, error: '无法解析该压缩包，请确认是有效的 .zip 文件');
    }

    final fileEntries = <({String normPath, ArchiveFile file})>[];
    var totalSize = 0;
    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      final norm = entry.name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
      if (norm.isEmpty || norm.startsWith('__MACOSX/')) continue;
      final baseName = norm.split('/').last;
      if (baseName.startsWith('.')) continue;
      if (!isSafeSkinRelativePath(norm)) {
        return (tempRoot: null, skinDir: null, error: '压缩包内包含不安全的文件路径');
      }
      final ext = p.extension(baseName).toLowerCase();
      if (!_allowedAssetExts.contains(ext)) continue;
      if (fileEntries.length >= maxEntries) {
        return (tempRoot: null, skinDir: null, error: '压缩包内文件数量过多');
      }
      totalSize += entry.size;
      if (totalSize > maxUncompressedBytes) {
        return (tempRoot: null, skinDir: null, error: '压缩包解压后体积超过限制');
      }
      fileEntries.add((normPath: norm, file: entry));
    }

    final manifestMatches = fileEntries
        .where((e) => e.normPath == 'skin.json' || e.normPath.endsWith('/skin.json'))
        .toList();
    if (manifestMatches.isEmpty) {
      return (tempRoot: null, skinDir: null, error: '压缩包中未找到 skin.json 配置文件');
    }
    // Prefer the shallowest skin.json in the archive.
    manifestMatches.sort(
      (a, b) => a.normPath.split('/').length.compareTo(b.normPath.split('/').length),
    );
    final chosenManifest = manifestMatches.first.normPath;
    final prefix = chosenManifest.contains('/')
        ? chosenManifest.substring(0, chosenManifest.lastIndexOf('/') + 1)
        : '';

    final tempRoot = await Directory.systemTemp.createTemp('mkz_skin_zip_');
    try {
      for (final item in fileEntries) {
        if (prefix.isNotEmpty && !item.normPath.startsWith(prefix)) continue;
        final rel = prefix.isNotEmpty
            ? item.normPath.substring(prefix.length)
            : item.normPath;
        if (!isSafeSkinRelativePath(rel)) continue;
        final outFile = File(p.join(tempRoot.path, rel));
        await outFile.parent.create(recursive: true);
        await outFile.writeAsBytes(item.file.content as List<int>);
      }
      return (tempRoot: tempRoot, skinDir: tempRoot, error: null);
    } catch (_) {
      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
      return (tempRoot: null, skinDir: null, error: '解压皮肤压缩包失败');
    }
  }

  /// Imports a `.zip` skin package (containing `skin.json` and optional assets).
  Future<SkinImportResult> importSkinZip(File zipFile) async {
    final extracted = await extractSkinZipToTemp(zipFile);
    if (extracted.error != null || extracted.skinDir == null) {
      return SkinImportResult(error: extracted.error ?? '无法导入该皮肤压缩包');
    }
    try {
      return await importSkinFolder(extracted.skinDir!);
    } finally {
      if (extracted.tempRoot != null && extracted.tempRoot!.existsSync()) {
        try {
          await extracted.tempRoot!.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// Imports a skin folder containing `skin.json` and its image assets.
  Future<SkinImportResult> importSkinFolder(Directory folder) async {
    final manifest = File(p.join(folder.path, 'skin.json'));
    if (!manifest.existsSync()) {
      return const SkinImportResult(error: '所选文件夹中缺少 skin.json 配置文件');
    }
    final raw = await manifest.readAsString();
    final parsed = parseSkinJson(raw, builtIn: false, directoryPath: folder.path);
    if (!parsed.isValid || parsed.skin == null) {
      return SkinImportResult(error: parsed.errors.first);
    }

    final root = await _resolveSkinsDirectory();
    if (root == null) {
      return const SkinImportResult(error: '当前平台不支持本地皮肤目录');
    }

    final skin = parsed.skin!;
    final targetDir = Directory(p.join(root.path, skin.id));
    if (p.canonicalize(folder.path) != p.canonicalize(targetDir.path)) {
      if (targetDir.existsSync()) {
        await targetDir.delete(recursive: true);
      }
      await _copyAllowedSkinAssets(folder, targetDir);
    }

    await reload();
    await selectSkin(skin.id);
    return SkinImportResult(skin: state.activeSkin);
  }

  static const Set<String> _allowedAssetExts = {
    '.json',
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
  };

  Future<void> _copyAllowedSkinAssets(Directory src, Directory dst) async {
    await dst.create(recursive: true);
    await for (final entity in src.list(recursive: false, followLinks: false)) {
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;
      if (entity is File) {
        final ext = p.extension(name).toLowerCase();
        if (_allowedAssetExts.contains(ext)) {
          await entity.copy(p.join(dst.path, name));
        }
      } else if (entity is Directory) {
        await _copyAllowedSkinAssets(entity, Directory(p.join(dst.path, name)));
      }
    }
  }

  Future<bool> deleteSkin(String skinId) async {
    final target = state.skins.where((s) => s.id == skinId).firstOrNull;
    if (target == null || target.builtIn) return false;

    final root = await _resolveSkinsDirectory();
    if (root != null) {
      final dir = Directory(p.join(root.path, skinId));
      if (dir.existsSync()) {
        await dir.delete(recursive: true);
      } else {
        final jsonFile = File(p.join(root.path, '$skinId.json'));
        if (jsonFile.existsSync()) {
          await jsonFile.delete();
        }
      }
    }
    if (state.activeSkinId == skinId) {
      await selectSkin(kDefaultSkinId);
    }
    await reload();
    return true;
  }

  /// Generates a starter [PlayerSkin] template from the user's current appearance.
  static PlayerSkin buildTemplateFromAppearance(
    AppearanceState appearance, {
    String id = 'my-custom-skin',
    String name = '我的自定义皮肤',
  }) {
    return PlayerSkin(
      id: id,
      name: name,
      version: '1.0.0',
      author: 'Custom',
      description: '基于当前播放器外观导出的可编辑皮肤模板',
      preferredMode: appearance.themeMode,
      palette: SkinPalette(
        seed: appearance.seedColor,
        scheme: appearance.schemeStyle,
      ),
      shape: SkinShape(
        cardRadius: appearance.uiStyle.cardRadius,
        itemRadius: appearance.uiStyle.itemRadius,
        buttonStyle: appearance.uiStyle == UiStylePreset.compact
            ? SkinButtonStyle.rounded
            : SkinButtonStyle.pill,
        buttonRadius: 12,
        borderWidth: 1,
        showBorder: appearance.uiStyle.showBorder,
      ),
      surface: const SkinSurface(
        backgroundOpacity: 0.22,
        backgroundBlur: 12,
        cardOpacity: 0.92,
      ),
    );
  }
}

final skinProvider = NotifierProvider<SkinNotifier, SkinState>(
  SkinNotifier.new,
);
