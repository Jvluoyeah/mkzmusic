import 'package:flutter/material.dart';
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
  });

  final MikazsukiMusicHandler handler;
  final Duration fallback;
  final double intensity;
  final bool compact, mobile;

  @override
  State<PlaybackSeekBar> createState() => _PlaybackSeekBarState();
}

class _PlaybackSeekBarState extends State<PlaybackSeekBar> {
  double? _preview;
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
              TimeUtils.formatDuration(total.inSeconds),
              style: style,
            );
            Widget slider = ProgressLight(
              intensity: widget.intensity,
              child: Slider(
                value: value,
                max: max > 0 ? max : 1,
                onChanged: max > 0 ? _drag : null,
                onChangeEnd: max > 0 ? _commit : null,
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
            if (widget.mobile) {
              slider = SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3.5,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 16,
                  ),
                ),
                child: slider,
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
                    children: [start, end],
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
