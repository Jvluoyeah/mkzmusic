import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../common/music_storage.dart';

class StorageCard extends StatefulWidget {
  const StorageCard({super.key});
  @override
  State<StorageCard> createState() => _StorageCardState();
}

class _StorageCardState extends State<StorageCard> {
  bool busy = false;
  String folder = '读取中…', program = '—', disk = '—', memory = '—';
  int days = 0;
  int limit = 100;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  String size(int bytes) => bytes < 1024
      ? '$bytes B'
      : bytes < 1048576
      ? '${(bytes / 1024).toStringAsFixed(1)} KB'
      : '${(bytes / 1048576).toStringAsFixed(1)} MB';

  Future<void> refresh({Future<void> Function()? action}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (action != null) await action();
      days =
          (await SharedPreferences.getInstance()).getInt(MusicStorage.auto) ??
          0;
      try {
        folder = await MusicStorage.display(await MusicStorage.folder());
      } catch (_) {
        folder = '请重新选择下载位置';
      }
      try {
        program = size(await MusicStorage.programBytes());
      } catch (_) {
        program = '暂不可用';
      }
      disk = size(await MusicStorage.cache());
      memory = size(PaintingBinding.instance.imageCache.currentSizeBytes);
      limit = PaintingBinding.instance.imageCache.maximumSizeBytes ~/ 1048576;
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('操作未完成，请检查文件夹权限和剩余空间')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasDisk = Platform.isAndroid || Platform.isMacOS || Platform.isIOS;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '下载与存储',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '刷新空间统计',
                  onPressed: busy ? null : () => refresh(),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.folder_outlined),
              title: const Text('歌曲下载位置'),
              subtitle: Text(
                folder,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: busy
                  ? null
                  : () => refresh(action: () => MusicStorage.pick()),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => refresh(action: () => MusicStorage.pick(reset: true)),
              child: const Text('恢复默认位置'),
            ),
            const Text('更改位置只影响后续下载，歌词和歌曲保存在一起。'),
            const Divider(height: 28),
            Text('${Platform.isAndroid ? "应用安装包" : "程序文件"}  $program'),
            if (hasDisk) Text('封面磁盘缓存  $disk'),
            Text('图片内存缓存  $memory'),
            const SizedBox(height: 12),
            const Text('图片缓存上限，超出后自动释放旧图'),
            Wrap(
              spacing: 6,
              children: [
                for (final n in [32, 64, 100, 160])
                  ChoiceChip(
                    label: Text('$n MB'),
                    selected: n == limit,
                    onSelected: busy
                        ? null
                        : (_) => refresh(
                            action: () async {
                              await (await SharedPreferences.getInstance())
                                  .setInt(MusicStorage.memoryLimit, n);
                              PaintingBinding
                                      .instance
                                      .imageCache
                                      .maximumSizeBytes =
                                  n * 1048576;
                            },
                          ),
                  ),
              ],
            ),
            if (hasDisk) ...[
              const SizedBox(height: 12),
              const Text('启动时自动清理旧缓存'),
              Wrap(
                spacing: 6,
                children: [
                  for (final n in [0, 7, 30, 90])
                    ChoiceChip(
                      label: Text(n == 0 ? '关闭' : '$n 天前'),
                      selected: days == n,
                      onSelected: busy
                          ? null
                          : (_) => refresh(
                              action: () async {
                                await (await SharedPreferences.getInstance())
                                    .setInt(MusicStorage.auto, n);
                                await MusicStorage.maintain();
                              },
                            ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            const Text('仅清理可重新加载的图片，不删除下载歌曲、歌词或设置。'),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: busy
                  ? null
                  : () => refresh(
                      action: () async {
                        PaintingBinding.instance.imageCache.clear();
                        await MusicStorage.cache(clearBefore: DateTime.now());
                      },
                    ),
              icon: const Icon(Icons.cleaning_services_outlined),
              label: const Text('清理缓存'),
            ),
          ],
        ),
      ),
    );
  }
}
