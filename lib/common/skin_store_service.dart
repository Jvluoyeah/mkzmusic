import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:mikazsukis_playlist/common/app_update_service.dart';
import 'package:mikazsukis_playlist/common/skin_model.dart';
import 'package:mikazsukis_playlist/common/skin_service.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// Compares semantic-like version strings (`1.2.0` > `1.1.9`).
bool isNewerSkinVersion(String remoteVersion, String localVersion) {
  List<int> parse(String raw) => RegExp(r'\d+')
      .allMatches(raw)
      .map((m) => int.tryParse(m.group(0) ?? '0') ?? 0)
      .toList(growable: false);
  final r = parse(remoteVersion);
  final l = parse(localVersion);
  final len = r.length > l.length ? r.length : l.length;
  for (var i = 0; i < len; i++) {
    final rv = i < r.length ? r[i] : 0;
    final lv = i < l.length ? l[i] : 0;
    if (rv != lv) return rv > lv;
  }
  return false;
}

class RemoteSkinItem {
  final String id;
  final String name;
  final String version;
  final String author;
  final String description;
  final String? mode;
  final List<Color> lightSwatches;
  final List<Color> darkSwatches;
  final bool hasBackground;
  final String? backgroundImage;
  final String? backgroundUrl;
  final String manifestUrl;
  final int downloads;
  final String uploadedAt;
  final String updatedAt;

  const RemoteSkinItem({
    required this.id,
    required this.name,
    required this.version,
    required this.author,
    required this.description,
    this.mode,
    required this.lightSwatches,
    required this.darkSwatches,
    required this.hasBackground,
    this.backgroundImage,
    this.backgroundUrl,
    required this.manifestUrl,
    required this.downloads,
    required this.uploadedAt,
    this.updatedAt = '',
  });

  List<Color> swatchesFor(Brightness brightness) {
    final list = brightness == Brightness.dark ? darkSwatches : lightSwatches;
    if (list.isNotEmpty) return list;
    return brightness == Brightness.dark
        ? const [Color(0xFF1ED760), Color(0xFF283034), Color(0xFF161618)]
        : const [Color(0xFF1ED760), Color(0xFFE8ECEF), Color(0xFFF8F9FA)];
  }

  static RemoteSkinItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'] is String ? (raw['id'] as String).trim() : '';
    final name = raw['name'] is String ? (raw['name'] as String).trim() : '';
    if (id.isEmpty || name.isEmpty) return null;

    List<Color> parseSwatches(Object? branch) {
      if (branch is! List) return const [];
      return branch
          .map(parseSkinColor)
          .whereType<Color>()
          .take(3)
          .toList(growable: false);
    }

    final swatches = raw['swatches'] is Map ? raw['swatches'] as Map : const {};
    return RemoteSkinItem(
      id: id,
      name: name,
      version: raw['version'] is String ? raw['version'] as String : '1.0.0',
      author: raw['author'] is String ? raw['author'] as String : '匿名作者',
      description: raw['description'] is String
          ? raw['description'] as String
          : '',
      mode: raw['mode'] is String ? raw['mode'] as String : null,
      lightSwatches: parseSwatches(swatches['light']),
      darkSwatches: parseSwatches(swatches['dark']),
      hasBackground: raw['hasBackground'] == true,
      backgroundImage: raw['backgroundImage'] is String
          ? raw['backgroundImage'] as String
          : null,
      backgroundUrl: raw['backgroundUrl'] is String
          ? raw['backgroundUrl'] as String
          : null,
      manifestUrl: raw['manifestUrl'] is String
          ? raw['manifestUrl'] as String
          : '/api/skins/$id/manifest',
      downloads: raw['downloads'] is num ? (raw['downloads'] as num).toInt() : 0,
      uploadedAt: raw['uploadedAt'] is String ? raw['uploadedAt'] as String : '',
      updatedAt: raw['updatedAt'] is String
          ? raw['updatedAt'] as String
          : (raw['uploadedAt'] is String ? raw['uploadedAt'] as String : ''),
    );
  }
}

class SkinUploadResult {
  final bool ok;
  final String message;
  final RemoteSkinItem? skin;
  final bool updated;

  const SkinUploadResult({
    required this.ok,
    required this.message,
    this.skin,
    this.updated = false,
  });
}

class SkinDeleteResult {
  final bool ok;
  final String message;

  const SkinDeleteResult({required this.ok, required this.message});
}

class SkinStoreService {
  static const String _prefTokensKey = 'skin_store_manage_tokens';

  static const List<String> defaultBaseUrls = [
    AppUpdateService.releasePageUrl,
    AppUpdateService.fallbackReleasePageUrl,
  ];

  static const int maxBackgroundBytes = 3 * 1024 * 1024;

  final Dio _dio;
  final List<String> _baseUrls;

  SkinStoreService({Dio? dio, List<String>? baseUrls})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 20),
              sendTimeout: const Duration(seconds: 25),
              headers: const {
                'Accept': 'application/json',
                'User-Agent': 'MikazsukisPlaylist-SkinStore/1.1',
              },
            ),
          ),
      _baseUrls = baseUrls ?? defaultBaseUrls;

  String _joinUrl(String base, String path) {
    final cleanBase = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    final cleanPath = path.startsWith('/') ? path : '/$path';
    return '$cleanBase$cleanPath';
  }

  Future<Map<String, String>> _loadTokens() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefTokensKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {}
    return {};
  }

  Future<void> _saveTokens(Map<String, String> tokens) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefTokensKey, jsonEncode(tokens));
  }

  /// Returns IDs of skins uploaded by this device.
  Future<Set<String>> ownedSkinIds() async {
    return (await _loadTokens()).keys.toSet();
  }

  Future<String?> getManageToken(String skinId) async {
    return (await _loadTokens())[skinId];
  }

  Future<void> saveManageToken(String skinId, String token) async {
    final tokens = await _loadTokens();
    tokens[skinId] = token;
    await _saveTokens(tokens);
  }

  Future<void> removeManageToken(String skinId) async {
    final tokens = await _loadTokens();
    if (tokens.remove(skinId) != null) {
      await _saveTokens(tokens);
    }
  }

  /// Fetches the online skin catalog from the store server.
  Future<({List<RemoteSkinItem> items, String? error})> fetchCatalog() async {
    for (final base in _baseUrls) {
      try {
        final resp = await _dio.get<dynamic>(_joinUrl(base, '/api/skins'));
        final data = resp.data;
        if (resp.statusCode == 200 && data is Map && data['skins'] is List) {
          final items = (data['skins'] as List)
              .map(RemoteSkinItem.fromJson)
              .whereType<RemoteSkinItem>()
              .toList(growable: false);
          return (items: items, error: null);
        }
      } catch (_) {}
    }
    return (items: const <RemoteSkinItem>[], error: '暂时无法连接皮肤商店，请检查网络后重试');
  }

  /// Downloads a skin manifest (and optional background image) and installs it locally.
  Future<SkinImportResult> downloadAndInstall(
    RemoteSkinItem item,
    SkinNotifier notifier,
  ) async {
    Directory? tempDir;
    try {
      String? manifestText;
      String? workingBase;
      for (final base in _baseUrls) {
        try {
          final resp = await _dio.get<String>(
            _joinUrl(base, item.manifestUrl),
            options: Options(responseType: ResponseType.plain),
          );
          if (resp.statusCode == 200 &&
              resp.data != null &&
              resp.data!.trim().isNotEmpty) {
            manifestText = resp.data!;
            workingBase = base;
            break;
          }
        } catch (_) {}
      }

      if (manifestText == null || workingBase == null) {
        return const SkinImportResult(error: '下载皮肤配置失败，请稍后重试');
      }

      final parsed = parseSkinJson(manifestText, builtIn: false);
      if (!parsed.isValid || parsed.skin == null) {
        return SkinImportResult(
          error: parsed.errors.isNotEmpty ? parsed.errors.first : '皮肤配置无效',
        );
      }

      tempDir = await Directory.systemTemp.createTemp('mkz_skin_dl_');
      final manifestFile = File(p.join(tempDir.path, 'skin.json'));
      await manifestFile.writeAsString(manifestText);

      final bgRel = parsed.skin!.surface.backgroundImage;
      if (item.hasBackground &&
          item.backgroundUrl != null &&
          bgRel != null &&
          isSafeSkinRelativePath(bgRel)) {
        final assetResp = await _dio.get<List<int>>(
          _joinUrl(workingBase, item.backgroundUrl!),
          options: Options(responseType: ResponseType.bytes),
        );
        if (assetResp.statusCode == 200 && assetResp.data != null) {
          final assetFile = File(p.join(tempDir.path, bgRel));
          await assetFile.parent.create(recursive: true);
          await assetFile.writeAsBytes(assetResp.data!);
        }
      }

      final result = await notifier.importSkinFolder(tempDir);
      if (result.ok) {
        try {
          await _dio.post<dynamic>(
            _joinUrl(workingBase, '/api/skins/${item.id}/download'),
          );
        } catch (_) {}
      }
      return result;
    } catch (_) {
      return const SkinImportResult(error: '下载皮肤时遇到网络问题，请重试');
    } finally {
      if (tempDir != null && tempDir.existsSync()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  Future<({Map<String, dynamic>? payload, String? error})> _buildUploadPayload(
    PlayerSkin skin,
  ) async {
    if (skin.builtIn || skin.isDefault) {
      return (payload: null, error: '内置皮肤无需上传，请选择自定义皮肤');
    }

    final payload = <String, dynamic>{'manifest': skin.toJson()};
    final bgRel = skin.surface.backgroundImage;
    if (bgRel != null) {
      final bgFile = skin.resolveBackgroundFile();
      if (bgFile == null || !bgFile.existsSync()) {
        return (payload: null, error: '找不到皮肤声明的背景图片，请确认文件完整后再上传');
      }
      final bytes = await bgFile.readAsBytes();
      if (bytes.length > maxBackgroundBytes) {
        return (payload: null, error: '背景图片超过 3 MB 限制，请压缩后再上传');
      }
      payload['backgroundBase64'] = base64Encode(bytes);
    }
    return (payload: payload, error: null);
  }

  /// Uploads a new skin or updates an owned skin if a local manage token exists.
  Future<SkinUploadResult> uploadSkin(PlayerSkin skin) async {
    final existingToken = await getManageToken(skin.id);
    if (existingToken != null && existingToken.isNotEmpty) {
      final updated = await updateSkin(skin.id, skin);
      // If the remote skin was removed (404), updateSkin clears the stale
      // manageToken so we can fall through and publish cleanly via POST.
      if (updated.ok || (await getManageToken(skin.id)) != null) {
        return updated;
      }
    }

    final built = await _buildUploadPayload(skin);
    if (built.error != null || built.payload == null) {
      return SkinUploadResult(ok: false, message: built.error ?? '皮肤配置无效');
    }

    for (final base in _baseUrls) {
      try {
        final resp = await _dio.post<dynamic>(
          _joinUrl(base, '/api/skins'),
          data: built.payload,
          options: Options(
            contentType: 'application/json',
            validateStatus: (code) => code != null && code < 500,
          ),
        );
        final data = resp.data;
        if (resp.statusCode == 201 || resp.statusCode == 200) {
          final uploaded = data is Map
              ? RemoteSkinItem.fromJson(data['skin'])
              : null;
          if (data is Map && data['manageToken'] is String) {
            await saveManageToken(skin.id, data['manageToken'] as String);
          }
          return SkinUploadResult(
            ok: true,
            message: '已成功上传「${skin.name}」到线上皮肤商店',
            skin: uploaded,
          );
        }
        if (data is Map && data['error'] is String) {
          return SkinUploadResult(ok: false, message: data['error'] as String);
        }
        return const SkinUploadResult(ok: false, message: '上传未通过校验，请检查皮肤配置');
      } catch (_) {}
    }
    return const SkinUploadResult(ok: false, message: '暂时无法连接皮肤商店，请稍后再试');
  }

  /// Updates an existing owned skin on the online store via `PUT /api/skins/<id>`.
  Future<SkinUploadResult> updateSkin(
    String targetSkinId,
    PlayerSkin newSkin,
  ) async {
    if (newSkin.id != targetSkinId) {
      return SkinUploadResult(
        ok: false,
        message: '更新包的皮肤标识必须为「$targetSkinId」（当前为「${newSkin.id}」）',
      );
    }
    final token = await getManageToken(targetSkinId);
    if (token == null || token.isEmpty) {
      return const SkinUploadResult(ok: false, message: '当前设备没有该皮肤的管理凭证，无法更新');
    }

    final built = await _buildUploadPayload(newSkin);
    if (built.error != null || built.payload == null) {
      return SkinUploadResult(ok: false, message: built.error ?? '皮肤配置无效');
    }

    for (final base in _baseUrls) {
      try {
        final resp = await _dio.put<dynamic>(
          _joinUrl(base, '/api/skins/$targetSkinId'),
          data: built.payload,
          options: Options(
            contentType: 'application/json',
            headers: {'X-Manage-Token': token},
            validateStatus: (code) => code != null && code < 500,
          ),
        );
        final data = resp.data;
        if (resp.statusCode == 200) {
          final updated = data is Map
              ? RemoteSkinItem.fromJson(data['skin'])
              : null;
          return SkinUploadResult(
            ok: true,
            updated: true,
            message: '已更新线上皮肤「${newSkin.name}」至 v${newSkin.version}',
            skin: updated,
          );
        }
        if (resp.statusCode == 404) {
          await removeManageToken(targetSkinId);
          return const SkinUploadResult(
            ok: false,
            message: '线上商店中未找到该皮肤，已清除本地管理凭证',
          );
        }
        if (data is Map && data['error'] is String) {
          return SkinUploadResult(ok: false, message: data['error'] as String);
        }
        return const SkinUploadResult(ok: false, message: '更新线上皮肤失败，请检查配置');
      } catch (_) {}
    }
    return const SkinUploadResult(ok: false, message: '暂时无法连接皮肤商店，请稍后再试');
  }

  /// Deletes an owned skin from the online store via `DELETE /api/skins/<id>`.
  Future<SkinDeleteResult> deleteRemoteSkin(String skinId) async {
    final token = await getManageToken(skinId);
    if (token == null || token.isEmpty) {
      return const SkinDeleteResult(ok: false, message: '当前设备没有该皮肤的管理凭证，无法下架');
    }

    for (final base in _baseUrls) {
      try {
        final resp = await _dio.delete<dynamic>(
          _joinUrl(base, '/api/skins/$skinId'),
          options: Options(
            headers: {'X-Manage-Token': token},
            validateStatus: (code) => code != null && code < 500,
          ),
        );
        final data = resp.data;
        if (resp.statusCode == 200) {
          await removeManageToken(skinId);
          return const SkinDeleteResult(ok: true, message: '已从线上皮肤商店下架该皮肤');
        }
        if (resp.statusCode == 404) {
          await removeManageToken(skinId);
          return const SkinDeleteResult(ok: true, message: '该皮肤已不在商店列表中');
        }
        if (data is Map && data['error'] is String) {
          return SkinDeleteResult(ok: false, message: data['error'] as String);
        }
        return const SkinDeleteResult(ok: false, message: '下架失败，请稍后再试');
      } catch (_) {}
    }
    return const SkinDeleteResult(ok: false, message: '暂时无法连接皮肤商店，请稍后再试');
  }
}
