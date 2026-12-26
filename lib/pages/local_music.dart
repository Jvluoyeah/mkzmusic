import 'dart:io';
import 'package:audio_service/audio_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog.dart';

const _formats = {
  '.mp3',
  '.aac',
  '.m4a',
  '.wav',
  '.flac',
  '.ogg',
  '.opus',
  '.aiff',
  '.alac',
};
MediaItem localTrack(File file) {
  final parts = p.basenameWithoutExtension(file.path).split(' - ');
  return MediaItem(
    id: file.uri.toString(),
    title: parts.first,
    artist: parts.length > 1 ? parts.skip(1).join(' - ') : '本地音乐',
    album: p.basename(file.parent.path),
  );
}

Future<List<MediaItem>> scanMusic(Directory dir) async {
  final songs = <MediaItem>[];
  await for (final file in dir.list(recursive: true, followLinks: false)) {
    if (file is File &&
        _formats.contains(p.extension(file.path).toLowerCase())) {
      songs.add(localTrack(file));
    }
  }
  songs.sort((a, b) => a.title.compareTo(b.title));
  return songs;
}

class LocalMusic extends StatefulWidget {
  const LocalMusic({super.key});
  @override
  State<LocalMusic> createState() => _LocalMusicState();
}

class _LocalMusicState extends State<LocalMusic> {
  List<MediaItem> tracks = [];
  bool busy = false;
  String message = '选择音乐文件夹，包含子文件夹';
  @override
  void initState() {
    super.initState();
    load(restore: true);
  }

  Future<void> load({bool restore = false, bool files = false}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (files) {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.audio,
          allowMultiple: true,
        );
        if (result == null) return;
        tracks = result.paths
            .whereType<String>()
            .map((s) => localTrack(File(s)))
            .toList();
      } else {
        final folder = restore
            ? prefs.getString('musicFolder')
            : await FilePicker.platform.getDirectoryPath();
        if (folder == null) return;
        tracks = await scanMusic(Directory(folder));
        await prefs.setString('musicFolder', folder);
      }
      message = tracks.isEmpty ? '未找到音乐，请尝试选择音频文件' : '共 ${tracks.length} 首';
    } catch (_) {
      message = '无法读取该目录或文件，请重新选择或直接选择音频文件';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('本地音乐')),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: busy ? null : () => load(),
                  icon: const Icon(Icons.folder_open_rounded),
                  label: const Text('扫描文件夹'),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => load(files: true),
                  icon: const Icon(Icons.library_music_rounded),
                  label: const Text('选择音频文件'),
                ),
              ],
            ),
          ),
          if (busy) const LinearProgressIndicator() else Text(message),
          Expanded(
            child: ListView.builder(
              itemCount: tracks.length,
              itemBuilder: (_, i) => trackTile(tracks, i, '本地音乐'),
            ),
          ),
        ],
      ),
    ),
  );
}
