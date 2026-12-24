import 'package:mikazsukis_playlist/pages/catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/pages/home/provider.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:mikazsukis_playlist/widgets/loading.dart';
import 'package:mikazsukis_playlist/widgets/song_context_menu.dart';

class TodayPage extends StatelessWidget {
  const TodayPage({super.key});

  @override
  Widget build(BuildContext context) {
    final dateTime = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('每日推荐')),
      body: Consumer(
        builder: (context, ref, child) {
          final album = ref.watch(recommendSongsProvider);
          return album.when(
            data: (today) => ListView.separated(
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: today.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final item = today[index];
                void playThis() => MikazsukiMusicHandler().updateQueue(
                      today,
                      index: index,
                      queueName:
                          'Today-${dateTime.year}-${dateTime.month}-${dateTime.day}',
                    );
                return SongContextMenuRegion(
                  song: item,
                  onPlayNow: playThis,
                  child: ListTile(
                    leading: CachedImage(
                      imageUrl: item.artUri?.toString() ?? '',
                      width: 48,
                      height: 48,
                      borderRadius: 12,
                      pWidth: 160,
                      pHeight: 160,
                    ),
                    title: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: SongCredits(item),
                    trailing: SongMoreButton(song: item, onPlayNow: playThis),
                    onTap: playThis,
                  ),
                );
              },
            ),
            loading: () => const Center(child: LoadingIndicator()),
            error: (_, __) => const Center(child: Text('加载每日推荐失败，请稍后重试')),
          );
        },
      ),
    );
  }
}
