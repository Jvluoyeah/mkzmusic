import 'dart:io';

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
