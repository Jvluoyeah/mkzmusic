import 'dart:io';
import 'package:flutter/painting.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'platform_channels.dart';

class MusicStorage {
  static const memoryLimit = 'imageCacheLimitMB';
  static const channel = StorageChannel.channel;
  static const destination = 'musicDownloadFolder';
  static const auto = 'musicCacheDays';

  static Future<String> folder() async =>
      (await SharedPreferences.getInstance()).getString(destination) ?? '';

  static Future<String> display(String value) async {
    if (value.isEmpty) return '默认下载目录';
    if (Platform.isAndroid) return Uri.parse(value).pathSegments.last;
    if (Platform.isMacOS) {
      try {
        final path = await channel.invokeMethod<String>(
          StorageChannel.resolve,
          value,
        );
        if (path == null) throw const FileSystemException('请重新选择下载目录');
        return path;
      } on PlatformException {
        throw const FileSystemException('请重新选择下载目录');
      } on MissingPluginException {
        throw const FileSystemException('请重新选择下载目录');
      }
    }
    return value;
  }

  static Future<void> pick({bool reset = false}) async {
    String? value;
    if (reset) {
      value = '';
    } else if (Platform.isAndroid || Platform.isMacOS) {
      try {
        value = await channel.invokeMethod<String>(StorageChannel.pick);
      } on PlatformException {
        return;
      } on MissingPluginException {
        return;
      }
    } else {
      value = await FilePicker.platform.getDirectoryPath(
        dialogTitle: '选择歌曲下载目录',
      );
    }
    if (value == null) return;
    if (value.isNotEmpty) await display(value);
    await (await SharedPreferences.getInstance()).setString(destination, value);
  }

  static Future<void> exportToTree({
    required String tree,
    required String group,
    required String path,
  }) {
    return channel.invokeMethod<void>(StorageChannel.exportFile, {
      'tree': tree,
      'group': group,
      'path': path,
    });
  }

  static Future<int> programBytes() async {
    if (Platform.isAndroid) {
      try {
        return await channel.invokeMethod<int>(StorageChannel.appSize) ?? 0;
      } on PlatformException {
        return 0;
      } on MissingPluginException {
        return 0;
      }
    }
    final exe = File(Platform.resolvedExecutable);
    final root = exe.parent;
    var total = 0;
    final mac = Platform.isMacOS && root.parent.path.endsWith('Contents');
    await for (final entry in (mac ? root.parent : root).list(
      followLinks: false,
    )) {
      if (entry is File &&
          (entry.path == exe.path ||
              p.extension(entry.path).toLowerCase() == '.dll' ||
              mac)) {
        total += await entry.length();
      } else if (entry is Directory &&
          (mac || ['data', 'lib'].contains(p.basename(entry.path)))) {
        await for (final f in entry.list(recursive: true, followLinks: false)) {
          if (f is File) total += await f.length();
        }
      }
    }
    return total;
  }

  static Future<int> scan(Directory temp, {DateTime? clearBefore}) async {
    var bytes = 0;
    for (final name in ['media_art', 'libCachedImageData']) {
      final dir = Directory(p.join(temp.path, name));
      if (await FileSystemEntity.type(dir.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        continue;
      }
      await for (final file in dir.list(followLinks: false)) {
        if (file is! File) continue;
        if (!const {
          '.jpg',
          '.jpeg',
          '.png',
          '.gif',
          '.webp',
          '.avif',
          '.bin',
          '.file',
        }.contains(p.extension(file.path).toLowerCase())) {
          continue;
        }
        try {
          final stat = await file.stat();
          if (clearBefore != null && stat.modified.isBefore(clearBefore)) {
            await file.delete();
          } else {
            bytes += stat.size;
          }
        } on FileSystemException {
          if (await file.exists()) bytes += (await file.stat()).size;
        }
      }
    }
    return bytes;
  }

  static Future<int> cache({DateTime? clearBefore}) async {
    // Windows and Linux use NetworkImage and share the system temp directory.
    if (Platform.isWindows || Platform.isLinux) return 0;
    return scan(await getTemporaryDirectory(), clearBefore: clearBefore);
  }

  static Future<void> maintain() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final limit = prefs.getInt(memoryLimit);
      if (limit != null && [32, 64, 100, 160].contains(limit)) {
        PaintingBinding.instance.imageCache.maximumSizeBytes = limit * 1048576;
      }
      final days = prefs.getInt(auto) ?? 0;
      if (days > 0) {
        await cache(clearBefore: DateTime.now().subtract(Duration(days: days)));
      }
    } on Exception {
      // Cache maintenance must never interrupt startup.
    }
  }
}
