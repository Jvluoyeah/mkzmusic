import 'lyric/mode/lyric_line.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../common/mikazsuki_music_handler.dart';
import '../utils/time_utils.dart';
import 'player_lighting.dart';

class PlaybackSeekBar extends StatefulWidget {
  const PlaybackSeekBar({
    super.key,
    required this.handler,
    required this.fallback,
    this.intensity = 1,
    this.compact = false,
    this.mobile = false,
    this.apple = false,
    this.center,
    this.lines = const [],
    this.offset = Duration.zero,
  });

  final MikazsukiMusicHandler handler;
  final Duration fallback;
  final double intensity;
  final bool compact, mobile, apple;
  final Widget? center;
  final List<LyricLine> lines;
  final Duration offset;

  @override
  State<PlaybackSeekBar> createState() => _PlaybackSeekBarState();
}

class _PlaybackSeekBarState extends State<PlaybackSeekBar> {
  double? _preview;
  int _hoverLine = -1;
  int _revision = 0;

  void _drag(double value) {
    _revision++;
    setState(() => _preview = value);
  }

  Future<void> _commit(double value) async {
    final revision = ++_revision;
    try {
      await widget.handler.seek(Duration(milliseconds: value.round()));
    } catch (_) {
      if (mounted && revision == _revision) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(const SnackBar(content: Text('未能跳到指定位置，请重试')));
      }
    } finally {
      if (mounted && revision == _revision) setState(() => _preview = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final handler = widget.handler;
    return StreamBuilder<Duration>(
      stream: handler.durationStream,
      initialData: handler.currentDuration,
      builder: (context, duration) {
        final actual = duration.data ?? Duration.zero;
        final total = actual > Duration.zero ? actual : widget.fallback;
        final max = total.inMilliseconds.toDouble();
        return StreamBuilder<Duration>(
          stream: handler.positionStream,
          initialData: handler.currentPosition,
          builder: (context, position) {
            final ms =
                _preview ??
                (position.data ?? Duration.zero).inMilliseconds.toDouble();
            final value = ms.clamp(0.0, max > 0 ? max : 0.0);
            final style = TextStyle(
              fontSize: widget.compact ? 11 : 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            );
            final start = Text(
              TimeUtils.formatDuration(value ~/ 1000),
              style: style,
            );
            final end = Text(
              widget.apple
                  ? '-${TimeUtils.formatDuration((max - value) ~/ 1000)}'
                  : TimeUtils.formatDuration(total.inSeconds),
              style: style,
            );
            Widget slider = ProgressLight(
              intensity: widget.intensity,
              child: Slider(
                value: value,
                max: max > 0 ? max : 1,
                onChangeStart: max > 0 && widget.mobile
                    ? (_) => HapticFeedback.selectionClick()
                    : null,
                onChanged: max > 0 ? _drag : null,
                onChangeEnd: max > 0
                    ? (v) {
                        if (widget.mobile) HapticFeedback.selectionClick();
                        _commit(v);
                      }
                    : null,
                semanticFormatterCallback: (v) =>
                    TimeUtils.formatDuration(v ~/ 1000),
              ),
            );
            if (widget.compact) {
              return SizedBox(
                height: 24,
                child: Row(
                  children: [
                    start,
                    Expanded(child: slider),
                    end,
                  ],
                ),
              );
            }
            if (widget.apple) {
              slider = SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: _preview == null ? 5 : 8,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 0,
                  ),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 8),
                ),
                child: slider,
              );
            }
            if (widget.mobile) {
              final active = _preview != null;
              slider = SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: active ? 5.5 : 3.5,
                  thumbShape: RoundSliderThumbShape(
                    enabledThumbRadius: active ? 8 : 6,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 18,
                  ),
                ),
                child: slider,
              );
            }
            {
              final index = widget.lines.isEmpty || _preview == null
                  ? (_hoverLine < widget.lines.length ? _hoverLine : -1)
                  : lyricIndexAt(
                      widget.lines,
                      Duration(milliseconds: value.round()) + widget.offset,
                    );
              final track = slider;
              slider = Stack(
                clipBehavior: Clip.none,
                children: [
                  if (widget.apple)
                    LayoutBuilder(
                      builder: (context, box) => MouseRegion(
                        onExit: (_) {
                          if (_hoverLine != -1) setState(() => _hoverLine = -1);
                        },
                        onHover: (event) {
                          if (_preview != null ||
                              widget.lines.isEmpty ||
                              box.maxWidth <= 16) {
                            return;
                          }
                          final fraction =
                              ((event.localPosition.dx - 8) /
                                      (box.maxWidth - 16))
                                  .clamp(0.0, 1.0);
                          final line = lyricIndexAt(
                            widget.lines,
                            Duration(milliseconds: (fraction * max).round()) +
                                widget.offset,
                          );
                          if (line != _hoverLine) {
                            setState(() => _hoverLine = line);
                          }
                        },
                        child: track,
                      ),
                    )
                  else
                    track,
                  if (index >= 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 36,
                      child: IgnorePointer(
                        child: Center(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black87,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              child: Text(
                                widget.lines[index].text,
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                slider,
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.mobile ? 6 : 12,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [start, ?widget.center, end],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
