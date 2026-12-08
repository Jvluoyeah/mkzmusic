import 'dart:async';

import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class SearchBarWithSuggestions extends StatefulWidget {
  final TextEditingController controller;
  final ValueChanged<String> onSubmit;
  final String hintText;
  final double height;

  const SearchBarWithSuggestions({
    super.key,
    required this.controller,
    required this.onSubmit,
    this.hintText = '搜索歌曲、歌手或专辑...',
    this.height = 44,
  });

  @override
  State<SearchBarWithSuggestions> createState() =>
      _SearchBarWithSuggestionsState();
}

class _SearchBarWithSuggestionsState extends State<SearchBarWithSuggestions> {
  final LayerLink _layerLink = LayerLink();
  final FocusNode _focusNode = FocusNode();
  OverlayEntry? _overlayEntry;
  Timer? _debounce;
  SearchSuggestResult _suggest = const SearchSuggestResult();
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
    widget.controller.addListener(_onTextChange);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _removeOverlay();
    _focusNode.removeListener(_onFocusChange);
    widget.controller.removeListener(_onTextChange);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (_focusNode.hasFocus) {
      if (widget.controller.text.trim().isNotEmpty) {
        _scheduleSuggest(widget.controller.text);
      }
    } else {
      Future.delayed(const Duration(milliseconds: 160), () {
        if (mounted && !_focusNode.hasFocus) {
          _removeOverlay();
        }
      });
    }
  }

  void _onTextChange() {
    final text = widget.controller.text.trim();
    if (text.isEmpty) {
      _debounce?.cancel();
      _suggest = const SearchSuggestResult();
      _loading = false;
      _removeOverlay();
      return;
    }
    if (_focusNode.hasFocus) {
      _scheduleSuggest(text);
    }
  }

  void _scheduleSuggest(String query) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () async {
      if (!mounted) return;
      _loading = true;
      _showOrUpdateOverlay();
      final res = await NeteaseApiService().searchSuggest(query);
      if (!mounted || widget.controller.text.trim() != query.trim()) return;
      _loading = false;
      _suggest = res;
      if (_focusNode.hasFocus && !_suggest.isEmpty) {
        _showOrUpdateOverlay();
      } else {
        _removeOverlay();
      }
    });
  }

  void _showOrUpdateOverlay() {
    if (_overlayEntry != null) {
      _overlayEntry!.markNeedsBuild();
      return;
    }
    final overlay = Overlay.of(context, rootOverlay: true);
    _overlayEntry = OverlayEntry(
      builder: (ctx) {
        final renderBox = context.findRenderObject() as RenderBox?;
        final width = renderBox?.size.width ?? 420.0;
        final cs = Theme.of(context).colorScheme;
        return Positioned(
          width: width,
          child: CompositedTransformFollower(
            link: _layerLink,
            showWhenUnlinked: false,
            offset: Offset(0, widget.height + 6),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset(0, (1 - t) * -8),
                  child: child,
                ),
              ),
              child: Material(
                elevation: 12,
                shadowColor: cs.shadow.withAlpha(70),
                color: cs.surfaceContainerHigh,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                  side: BorderSide(color: cs.outlineVariant.withAlpha(110)),
                ),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 380),
                  child: _loading && _suggest.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_suggest.keywords.isNotEmpty) ...[
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 4, 16, 4),
                                  child: Text(
                                    '搜索建议',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                ..._suggest.keywords.take(6).map((kw) {
                                  return ListTile(
                                    dense: true,
                                    visualDensity: VisualDensity.compact,
                                    leading: Icon(
                                      HugeIconsStroke.search01,
                                      size: 16,
                                      color: cs.onSurfaceVariant,
                                    ),
                                    title: Text(
                                      kw,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 13.5),
                                    ),
                                    onTap: () => _commitSearch(kw),
                                  );
                                }),
                              ],
                              if (_suggest.songs.isNotEmpty) ...[
                                if (_suggest.keywords.isNotEmpty)
                                  const Divider(height: 10),
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 4, 16, 4),
                                  child: Text(
                                    '单曲直达（点击立即播放）',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: cs.primary,
                                    ),
                                  ),
                                ),
                                ..._suggest.songs.map((song) {
                                  return ListTile(
                                    dense: true,
                                    visualDensity: VisualDensity.compact,
                                    leading: Icon(
                                      HugeIconsSolid.play,
                                      size: 15,
                                      color: cs.primary,
                                    ),
                                    title: Text(
                                      song.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                    subtitle: Text(
                                      song.artist ?? '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    onTap: () {
                                      _removeOverlay();
                                      _focusNode.unfocus();
                                      MikazsukiMusicHandler().updateQueue(
                                        _suggest.songs,
                                        index: _suggest.songs.indexOf(song),
                                        queueName: 'suggest-play',
                                      );
                                    },
                                  );
                                }),
                              ],
                              if (_suggest.artists.isNotEmpty) ...[
                                const Divider(height: 10),
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 4, 16, 6),
                                  child: Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: _suggest.artists.map((artist) {
                                      return ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        avatar: const Icon(
                                          Icons.person_outline_rounded,
                                          size: 14,
                                        ),
                                        label: Text(
                                          artist,
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                        shape: const StadiumBorder(),
                                        onPressed: () => _commitSearch(artist),
                                      );
                                    }).toList(),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_overlayEntry!);
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _commitSearch(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    widget.controller.text = q;
    _removeOverlay();
    _focusNode.unfocus();
    widget.onSubmit(q);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return CompositedTransformTarget(
      link: _layerLink,
      child: SizedBox(
        height: widget.height,
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: widget.controller,
          builder: (context, value, _) {
            return TextField(
              controller: widget.controller,
              focusNode: _focusNode,
              textInputAction: TextInputAction.search,
              onSubmitted: _commitSearch,
              decoration: InputDecoration(
                hintText: widget.hintText,
                prefixIcon: const Icon(HugeIconsStroke.search01, size: 19),
                suffixIcon: value.text.isNotEmpty
                    ? IconButton(
                        iconSize: 18,
                        onPressed: () {
                          widget.controller.clear();
                          _removeOverlay();
                        },
                        icon: const Icon(Icons.close_rounded),
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 0,
                ),
                fillColor: cs.surfaceContainerHigh,
              ),
            );
          },
        ),
      ),
    );
  }
}
