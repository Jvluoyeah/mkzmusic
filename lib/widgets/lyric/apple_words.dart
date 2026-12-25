import 'package:flutter/material.dart';
import 'mode/lyric_line.dart';

/// Only the live line listens to position events. Shape the entire line once
/// so highlighting never changes kerning, wraps or the height of the list.
class AppleWords extends StatefulWidget {
  // Keep the unsung part of the current cue brighter than adjacent lines.
  static const unsungColor = Color(0xA8FFFFFF);

  const AppleWords({
    super.key,
    required this.line,
    required this.positions,
    required this.initial,
    required this.offset,
    required this.glow,
  });
  final LyricLine line;
  final Stream<Duration> positions;
  final Duration initial, offset;
  final bool glow;
  @override
  State<AppleWords> createState() => _AppleWordsState();
}

class _AppleWordsState extends State<AppleWords> {
  final _text = TextPainter();
  final _dim = TextPainter();
  final _boxes = <List<TextBox>>[];
  Object? _layout;

  @override
  void dispose() {
    _text.dispose();
    _dim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inherited = DefaultTextStyle.of(context);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final style = inherited.style.copyWith(
      color: Colors.white,
      shadows: const [],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final key = (
          box.maxWidth,
          widget.line,
          style,
          direction,
          scaler,
          inherited.textAlign,
        );
        if (key != _layout) {
          _layout = key;
          for (final p in [_text, _dim]) {
            p
              ..textDirection = direction
              ..textAlign = inherited.textAlign ?? TextAlign.start
              ..textScaler = scaler
              ..text = TextSpan(
                text: widget.line.text,
                style: p == _dim
                    ? style.copyWith(color: AppleWords.unsungColor)
                    : style,
              )
              ..layout(minWidth: box.maxWidth, maxWidth: box.maxWidth);
          }
          _boxes.clear();
          int index = 0;
          for (final word in widget.line.words) {
            final end = index + word.text.length;
            _boxes.add(
              _text.getBoxesForSelection(
                TextSelection(baseOffset: index, extentOffset: end),
              ),
            );
            index = end;
          }
        }
        return Semantics(
          label: widget.line.text,
          child: RepaintBoundary(
            child: StreamBuilder<Duration>(
              stream: widget.positions,
              initialData: widget.initial,
              builder: (_, snap) {
                final ms = ((snap.data ?? widget.initial) + widget.offset)
                    .inMilliseconds
                    .toDouble();
                return TweenAnimationBuilder<double>(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 65),
                  tween: Tween(begin: ms, end: ms),
                  builder: (_, t, _) =>
                      widget.line.words.isEmpty ||
                          t <= widget.line.words.first.startMs
                      ? Text(
                          widget.line.text,
                          style: style.copyWith(color: AppleWords.unsungColor),
                        )
                      : CustomPaint(
                          size: _text.size,
                          painter: _Sweep(
                            _text,
                            _dim,
                            _boxes,
                            widget.line.words,
                            t,
                            widget.glow,
                            key,
                          ),
                        ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _Sweep extends CustomPainter {
  _Sweep(
    this.text,
    this.dim,
    this.boxes,
    this.words,
    this.ms,
    this.glow,
    this.layout,
  );
  final TextPainter text, dim;
  final List<List<TextBox>> boxes;
  final List<LyricWord> words;
  final double ms;
  final bool glow;
  final Object layout;

  @override
  void paint(Canvas canvas, Size size) {
    dim.paint(canvas, Offset.zero);

    final litBoxes = <({Rect rect, double fillWidth, bool ltr, double progress})>[];
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      final progress = ((ms - word.startMs) / word.durationMs).clamp(0.0, 1.0);
      if (progress <= 0) continue;
      final regions = boxes[i];
      var remaining =
          regions.fold<double>(0, (w, b) => w + b.toRect().width) * progress;
      for (final b in regions) {
        final r = b.toRect();
        final w = remaining.clamp(0.0, r.width);
        if (w <= 0) break;
        final ltr = b.direction == TextDirection.ltr;
        litBoxes.add((
          rect: r,
          fillWidth: w,
          ltr: ltr,
          progress: progress,
        ));
        if (glow && progress < 1 && remaining <= r.width) {
          final x = ltr ? r.left + w : r.right - w;
          final intensity = (progress * (1 - progress) * 4.0).clamp(0.0, 1.0);
          canvas.drawCircle(
            Offset(x, r.center.dy),
            r.height * .36,
            Paint()
              ..color = Colors.white.withValues(alpha: 0.34 * intensity)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, r.height * .34),
          );
        }
        remaining -= w;
      }
    }
    if (litBoxes.isEmpty) return;

    // Render illuminated lyrics inside a single saveLayer and apply soft
    // feathered horizontal gradient masks on active word fronts (Apple Music
    // luminance feather instead of a hard rectangular cut).
    final layerRect = Rect.fromLTWH(-8, -6, size.width + 16, size.height + 12);
    canvas.saveLayer(layerRect, Paint());
    text.paint(canvas, Offset.zero);

    canvas.saveLayer(layerRect, Paint()..blendMode = BlendMode.dstIn);
    final solidPaint = Paint()..color = Colors.white;
    for (final seg in litBoxes) {
      final r = seg.rect;
      final top = r.top - 3;
      final height = r.height + 6;
      if (seg.progress >= 0.999 || seg.fillWidth >= r.width - 0.5) {
        canvas.drawRect(Rect.fromLTWH(r.left - 1, top, r.width + 2, height), solidPaint);
        continue;
      }
      final feather = (r.height * 0.72).clamp(12.0, 28.0);
      if (seg.ltr) {
        final edge = r.left + seg.fillWidth;
        final solidEnd = (edge - feather * 0.45).clamp(r.left, r.right);
        final fadeEnd = (edge + feather * 0.55).clamp(solidEnd + 1.0, r.right + 4.0);
        if (solidEnd > r.left) {
          canvas.drawRect(
            Rect.fromLTWH(r.left - 1, top, solidEnd - r.left + 1, height),
            solidPaint,
          );
        }
        final gradRect = Rect.fromLTWH(solidEnd, top, fadeEnd - solidEnd, height);
        canvas.drawRect(
          gradRect,
          Paint()
            ..shader = const LinearGradient(
              colors: [Colors.white, Color(0x00FFFFFF)],
            ).createShader(gradRect),
        );
      } else {
        final edge = r.right - seg.fillWidth;
        final solidStart = (edge + feather * 0.45).clamp(r.left, r.right);
        final fadeStart = (edge - feather * 0.55).clamp(r.left - 4.0, solidStart - 1.0);
        if (r.right > solidStart) {
          canvas.drawRect(
            Rect.fromLTWH(solidStart, top, r.right - solidStart + 1, height),
            solidPaint,
          );
        }
        final gradRect = Rect.fromLTWH(fadeStart, top, solidStart - fadeStart, height);
        canvas.drawRect(
          gradRect,
          Paint()
            ..shader = const LinearGradient(
              colors: [Color(0x00FFFFFF), Colors.white],
            ).createShader(gradRect),
        );
      }
    }
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Sweep old) =>
      ms != old.ms || glow != old.glow || layout != old.layout;
}
