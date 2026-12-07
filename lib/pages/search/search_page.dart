import 'package:audio_service/audio_service.dart';
import 'package:bujuan_music/common/bujuan_music_handler.dart';
import 'package:bujuan_music/common/netease_api_service.dart';
import 'package:bujuan_music/pages/main/provider.dart';
import 'package:bujuan_music/utils/time_utils.dart';
import 'package:bujuan_music/widgets/cache_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class SearchPage extends ConsumerStatefulWidget {
  final String? initialQuery;

  const SearchPage({super.key, this.initialQuery});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final TextEditingController _controller;
  List<MediaItem> _results = const [];
  bool _loading = false;
  String? _error;

  static const _quickTags = [
    '周杰伦',
    '陈奕迅',
    '林俊杰',
    'YOASOBI',
    '初音未来',
    '告五人',
  ];

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery ?? '');
    if ((widget.initialQuery ?? '').trim().isNotEmpty) {
      _search(widget.initialQuery!);
    }
  }

  @override
  void didUpdateWidget(covariant SearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialQuery != oldWidget.initialQuery &&
        (widget.initialQuery ?? '').trim().isNotEmpty) {
      _controller.text = widget.initialQuery!;
      _search(widget.initialQuery!);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await NeteaseApiService().searchSongs(trimmed, limit: 40);
      if (mounted) {
        setState(() {
          _results = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '搜索失败，请确认 api-enhanced 服务已连接 ($e)';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final playingMedia = ref.watch(mediaItemProvider).value;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  textInputAction: TextInputAction.search,
                  onSubmitted: _search,
                  decoration: InputDecoration(
                    hintText: '搜索歌曲、歌手、专辑...',
                    prefixIcon: const Padding(
                      padding: EdgeInsets.only(left: 16, right: 8),
                      child: Icon(HugeIconsStroke.search01),
                    ),
                    suffixIcon: _controller.text.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _controller.clear();
                              setState(() {
                                _results = const [];
                                _error = null;
                              });
                            },
                            icon: const Icon(Icons.close_rounded),
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: () => _search(_controller.text),
                icon: const Icon(HugeIconsStroke.search01, size: 18),
                label: const Text('搜索'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _quickTags.map((tag) {
              return ActionChip(
                label: Text(tag),
                shape: const StadiumBorder(),
                onPressed: () {
                  _controller.text = tag;
                  _search(tag);
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Text(
                          _error!,
                          style: TextStyle(color: cs.error),
                          textAlign: TextAlign.center,
                        ),
                      )
                    : _results.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  HugeIconsStroke.musicNote03,
                                  size: 48,
                                  color: cs.onSurfaceVariant.withAlpha(120),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  '输入关键词搜索海量云音乐曲库',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyLarge
                                      ?.copyWith(color: cs.onSurfaceVariant),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            itemCount: _results.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 6),
                            itemBuilder: (context, index) {
                              final item = _results[index];
                              final isCurrent = playingMedia?.id == item.id;
                              return Material(
                                color: isCurrent
                                    ? cs.primaryContainer.withAlpha(140)
                                    : cs.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(18),
                                child: ListTile(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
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
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: isCurrent ? cs.primary : null,
                                    ),
                                  ),
                                  subtitle: Text(
                                    [
                                      item.artist ?? '',
                                      if ((item.album ?? '').isNotEmpty)
                                        item.album!,
                                    ].where((s) => s.isNotEmpty).join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: Text(
                                    TimeUtils.formatDuration(
                                      (item.duration ?? Duration.zero).inSeconds,
                                    ),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(color: cs.onSurfaceVariant),
                                  ),
                                  onTap: () {
                                    BujuanMusicHandler().updateQueue(
                                      _results,
                                      index: index,
                                      queueName: 'search-${_controller.text}',
                                    );
                                  },
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
