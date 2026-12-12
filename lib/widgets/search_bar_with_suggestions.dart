import 'dart:async';

import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class SearchBarWithSuggestions extends StatefulWidget {
  final TextEditingController controller;
  final ValueChanged<String> onSubmit;
  final Future<SearchSuggestResult> Function(String)? loadSuggestions;
  final String hintText;
  final double height;

  const SearchBarWithSuggestions({
    super.key,
    required this.controller,
    required this.onSubmit,
    this.loadSuggestions,
    this.hintText = '搜索歌曲、歌手或专辑...',
    this.height = 44,
  });

  @override
  State<SearchBarWithSuggestions> createState() =>
      _SearchBarWithSuggestionsState();
}

class _SearchBarWithSuggestionsState extends State<SearchBarWithSuggestions>
    with WidgetsBindingObserver {
  final LayerLink _layerLink = LayerLink();
  final FocusNode _focusNode = FocusNode();
  OverlayEntry? _overlayEntry;
  Timer? _debounce;
  SearchSuggestResult _suggest = const SearchSuggestResult();
  bool _loading = false;

  int _requestId = 0;
  bool _keyboardVisible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resetSuggestions();
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!_focusNode.hasFocus) {
      _resetSuggestions();
    } else {
      _keyboardVisible = View.of(context).viewInsets.bottom > 0;
    }
  }

  @override
  void didChangeMetrics() {
    // Android's back gesture can hide the IME without changing focus.
    if (!_focusNode.hasFocus) return;
    final visible = View.of(context).viewInsets.bottom > 0;
    if (_keyboardVisible && !visible) _dismiss();
    _keyboardVisible = visible;
  }

  void _resetSuggestions() {
    ++_requestId;
    _debounce?.cancel();
    _loading = false;
    _suggest = const SearchSuggestResult();
    _removeOverlay();
  }

  void _dismiss() {
    _resetSuggestions();
    _focusNode.unfocus();
  }

  void _scheduleSuggest(String text) {
    final query = text.trim();
    if (query.isEmpty) {
      _resetSuggestions();
      return;
    }
    _debounce?.cancel();
    final id = ++_requestId;
    bool current() =>
        mounted &&
        id == _requestId &&
        _focusNode.hasFocus &&
        widget.controller.text.trim() == query;
    _debounce = Timer(const Duration(milliseconds: 200), () async {
      if (!current()) return;
      _loading = true;
      _showOrUpdateOverlay();
      final load = widget.loadSuggestions ?? NeteaseApiService().searchSuggest;
      final result = await load(query);
      if (!current()) return;
      _loading = false;
      _suggest = result;
      if (result.isEmpty) {
        _removeOverlay();
      } else {
        _showOrUpdateOverlay();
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
        if (renderBox == null || !renderBox.hasSize) {
          return const SizedBox.shrink();
        }
        final width = renderBox.size.width;
        final viewport = MediaQuery.of(ctx);
        final top = renderBox.localToGlobal(Offset.zero).dy + widget.height + 6;
        final available =
            viewport.size.height -
            viewport.viewInsets.bottom -
            viewport.padding.bottom -
            top -
            8;
        if (available < 56) return const SizedBox.shrink();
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
                  child: TextFieldTapRegion(groupId: _focusNode, child: child!),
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
                  constraints: BoxConstraints(
                    maxHeight: available.clamp(0.0, 380.0),
                  ),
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
                                      final songs = _suggest.songs;
                                      _dismiss();
                                      MikazsukiMusicHandler().updateQueue(
                                        songs,
                                        index: songs.indexOf(song),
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
    _overlayEntry?.dispose();
    _overlayEntry = null;
  }

  void _commitSearch(String query) {
    final q = query.trim();
    _dismiss();
    if (q.isEmpty) return;
    widget.controller.text = q;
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
              groupId: _focusNode,
              onTapOutside: (_) => _dismiss(),
              onTap: () => _scheduleSuggest(widget.controller.text),
              onChanged: _scheduleSuggest,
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
                          _resetSuggestions();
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
