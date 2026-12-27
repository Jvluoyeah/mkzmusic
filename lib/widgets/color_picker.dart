import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../common/theme_settings.dart';
import '../common/skin_model.dart';

bool showsManualPalette(BuildContext context, AppearanceState style) =>
    !style.followCoverColor &&
    style.schemeStyle != ColorSchemeStyle.monochrome &&
    (style.overrideSkinColors ||
        AppSkinTheme.of(context).skinId == kDefaultSkinId);

final colorSampleKey = GlobalKey();

class CustomThemeButton extends ConsumerWidget {
  const CustomThemeButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(appearanceProvider);
    final custom = parseColorCode(style.colorPresetId) != null;
    final active = custom && showsManualPalette(context, style);
    return TextButton.icon(
      icon: Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          color: style.seedColor,
          shape: BoxShape.circle,
          border: Border.all(color: Theme.of(context).colorScheme.outline),
        ),
        child: active
            ? Icon(
                Icons.check_rounded,
                size: 14,
                color: contrastingInk(style.seedColor),
              )
            : null,
      ),
      label: Text(custom ? '自定义主题色  ${colorCode(style.seedColor)}' : '自定义主题色'),
      onPressed: () async {
        final color = await pickAppColor(context, style.seedColor, theme: true);
        if (color != null && context.mounted) {
          await ref.read(appearanceProvider.notifier).setCustomColor(color);
        }
      },
    );
  }
}

Future<Color?> pickAppColor(
  BuildContext context,
  Color initial, {
  bool theme = false,
  String? title,
}) async {
  final boundary =
      colorSampleKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
  ui.Image? image;
  if (boundary != null && boundary.hasSize) {
    try {
      image = await boundary.toImage(
        pixelRatio: math.min(1.0, 1400 / boundary.size.longestSide),
      );
    } catch (_) {}
  }
  if (!context.mounted) {
    image?.dispose();
    return null;
  }
  return showDialog<Color>(
    context: context,
    builder: (_) => _Picker(initial, image, theme, title),
  );
}

class _Picker extends StatefulWidget {
  final Color color;
  final ui.Image? image;
  final bool theme;
  final String? title;
  const _Picker(this.color, this.image, this.theme, this.title);
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late HSVColor hsv = HSVColor.fromColor(widget.color);
  late final code = TextEditingController(text: colorCode(widget.color));
  bool valid = true;
  bool sampling = false;
  bool loading = false;
  ui.Image? file;
  ui.Image? get source => file ?? widget.image;
  List<int>? pixels;
  bool pixelsPremultiplied = false;
  Offset? cursor;
  @override
  void dispose() {
    code.dispose();
    widget.image?.dispose();
    file?.dispose();
    super.dispose();
  }

  void update(HSVColor value) {
    setState(() {
      hsv = value;
      valid = true;
      code.text = colorCode(value.toColor());
    });
  }

  Future<void> sample(bool fromFile) async {
    if (loading) return;
    setState(() => loading = true);
    ui.Image? next;
    try {
      if (fromFile) {
        final pick = await FilePicker.platform.pickFiles(
          type: FileType.image,
          withData: true,
        );
        final picked = (pick != null && pick.files.isNotEmpty)
            ? pick.files.single
            : null;
        if (picked == null || !mounted) return;
        Uint8List? rawBytes = picked.bytes;
        if ((rawBytes == null || rawBytes.isEmpty) &&
            picked.path != null &&
            picked.path!.isNotEmpty) {
          rawBytes = await File(picked.path!).readAsBytes();
        }
        if (rawBytes == null || rawBytes.isEmpty || !mounted) {
          throw StateError('Empty image bytes');
        }
        final codec = await ui.instantiateImageCodec(
          rawBytes,
          targetWidth: 1200,
          allowUpscaling: false,
        );
        try {
          next = (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      }
      final target = next ?? widget.image;
      if (target == null) return;
      ByteData? data;
      var premultiplied = false;
      try {
        data = await target.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
      } catch (_) {}
      if (data == null) {
        data = await target.toByteData(format: ui.ImageByteFormat.rawRgba);
        premultiplied = true;
      }
      if (!mounted || data == null) return;
      file?.dispose();
      file = fromFile ? next : null;
      next = null;
      pixels = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      pixelsPremultiplied = premultiplied;
      cursor = null;
      sampling = true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(const SnackBar(content: Text('无法读取这张图片，请换一张重试')));
      }
    } finally {
      next?.dispose();
      if (mounted) setState(() => loading = false);
    }
  }

  Widget surface() {
    final image = sampling ? source : null;
    return LayoutBuilder(
      builder: (context, box) {
        final maxW = box.maxWidth;
        final maxH = box.maxHeight.isFinite ? box.maxHeight : 220.0;
        final scale = image == null ? 1.0 : image.width / image.height;
        double width = image == null ? math.min(maxW, maxH) : maxW;
        double height = width / scale;
        if (height > maxH) {
          height = maxH;
          width = height * scale;
        }
        final center = Offset(width / 2, height / 2);
        void choose(Offset p) {
          if (image == null) {
            final delta = p - center;
            update(
              HSVColor.fromAHSV(
                1,
                (delta.direction * 180 / math.pi + 360) % 360,
                (delta.distance / center.dx).clamp(0.0, 1.0),
                hsv.value == 0 ? 1 : hsv.value,
              ),
            );
          } else {
            final bytes = pixels;
            if (bytes == null) return;
            final x = (p.dx / width * image.width).floor().clamp(
              0,
              image.width - 1,
            );
            final y = (p.dy / height * image.height).floor().clamp(
              0,
              image.height - 1,
            );
            final offset = 4 * (y * image.width + x);
            if (offset + 3 >= bytes.length) return;
            var r = bytes[offset];
            var g = bytes[offset + 1];
            var b = bytes[offset + 2];
            final a = bytes[offset + 3];
            if (pixelsPremultiplied && a > 0 && a < 255) {
              r = (r * 255 ~/ a).clamp(0, 255);
              g = (g * 255 ~/ a).clamp(0, 255);
              b = (b * 255 ~/ a).clamp(0, 255);
            }
            cursor = Offset(p.dx.clamp(0.0, width), p.dy.clamp(0.0, height));
            update(HSVColor.fromColor(Color.fromARGB(255, r, g, b)));
          }
        }

        final point = image != null
            ? cursor
            : center +
                  Offset.fromDirection(
                    hsv.hue * math.pi / 180,
                    hsv.saturation * center.dx,
                  );
        return Center(
          child: MouseRegion(
            cursor: SystemMouseCursors.precise,
            child: RawGestureDetector(
              key: const ValueKey('color-surface'),
              behavior: HitTestBehavior.opaque,
              gestures: <Type, GestureRecognizerFactory>{
                _SurfaceDragRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      _SurfaceDragRecognizer
                    >(
                      () => _SurfaceDragRecognizer(choose),
                      (instance) => instance.onPoint = choose,
                    ),
              },
              child: SizedBox(
                width: width,
                height: height,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (image != null)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Theme.of(context).colorScheme.outlineVariant,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: RawImage(image: image, fit: BoxFit.fill),
                          ),
                        ),
                      )
                    else
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: SweepGradient(
                              colors: [
                                for (int i = 0; i <= 6; i++)
                                  HSVColor.fromAHSV(
                                    1,
                                    i * 60.0,
                                    1,
                                    1,
                                  ).toColor(),
                              ],
                            ),
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const RadialGradient(
                                colors: [Colors.white, Color(0x00ffffff)],
                              ),
                            ),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black.withValues(
                                  alpha: hsv.value == 0
                                      ? 0
                                      : (1 - hsv.value) * 0.72,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (point != null)
                      Positioned(
                        left: point.dx - 9,
                        top: point.dy - 9,
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: hsv.toColor(),
                            border: Border.all(color: Colors.white, width: 2),
                            boxShadow: const [
                              BoxShadow(color: Colors.black54, blurRadius: 4),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.all(12),
    scrollable: true,
    title: Text(widget.title ?? (widget.theme ? '自定义主题色' : '自定义颜色')),
    content: SizedBox(
      width: 340,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () => setState(() => sampling = false),
                icon: const Icon(Icons.color_lens_outlined),
                label: const Text('色轮'),
              ),
              if (widget.image != null)
                TextButton.icon(
                  onPressed: loading ? null : () => sample(false),
                  icon: const Icon(Icons.colorize_rounded),
                  label: const Text('页面取色'),
                ),
              TextButton.icon(
                onPressed: loading ? null : () => sample(true),
                icon: const Icon(Icons.image_outlined),
                label: const Text('图片取色'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(height: sampling ? 280 : 220, child: surface()),
          const SizedBox(height: 12),
          Row(
            children: [
              const Text('明度'),
              Expanded(
                child: Slider(
                  value: hsv.value,
                  onChanged: (v) => update(hsv.withValue(v)),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: hsv.toColor(),
                  border: Border.all(color: Theme.of(context).dividerColor),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: code,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'HEX 颜色代码',
                    hintText: '#3366FF',
                    errorText: valid ? null : '请输入 3 或 6 位十六进制颜色',
                  ),
                  onChanged: (v) {
                    final color = parseColorCode(v);
                    setState(() {
                      valid = color != null;
                      if (color != null) {
                        hsv = HSVColor.fromColor(color);
                        cursor = null;
                      }
                    });
                  },
                ),
              ),
            ],
          ),
          if (widget.theme)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                '主色使用所选颜色，背景和辅助色随主题深浅调整。应用后关闭封面跟色和黑白模式。',
                style: TextStyle(fontSize: 12),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: valid && !loading
            ? () => Navigator.pop(context, hsv.toColor())
            : null,
        child: const Text('应用'),
      ),
    ],
  );
}

/// Immediately claims pointer drags inside the color wheel / eyedropper so the
/// surrounding scrollable dialog never steals vertical touch drags on mobile.
class _SurfaceDragRecognizer extends OneSequenceGestureRecognizer {
  ValueChanged<Offset> onPoint;
  int? _pointer;

  _SurfaceDragRecognizer(this.onPoint);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    startTrackingPointer(event.pointer, event.transform);
    resolve(GestureDisposition.accepted);
    onPoint(event.localPosition);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      onPoint(event.localPosition);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      stopTrackingPointer(event.pointer);
      _pointer = null;
    }
  }

  @override
  String get debugDescription => 'color-surface-drag';

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointer = null;
  }
}
