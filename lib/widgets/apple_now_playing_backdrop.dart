import 'dart:io' show Platform;
import 'package:flutter/services.dart' show MethodChannel;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../common/apple_options.dart';
import 'cache_image.dart';

class AppleFluidBackdrop extends StatefulWidget {
  final String artUrl;
  final Color accentColor;
  final bool isPlaying;
  final AppleOptions options;

  const AppleFluidBackdrop({
    super.key,
    this.options = const AppleOptions(),
    required this.artUrl,
    required this.accentColor,
    required this.isPlaying,
  });

  @override
  State<AppleFluidBackdrop> createState() => _AppleFluidBackdropState();
}

class _AppleFluidBackdropState extends State<AppleFluidBackdrop>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _phase = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker(_tick);
  late final _fade =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 850),
        value: 1,
      )..addStatusListener((s) {
        if (s == AnimationStatus.completed) {
          _old?.dispose();
          _old = null;
        }
      });
  ImageStream? _stream;
  late final _listener = ImageStreamListener(
    _loaded,
    onError: (_, __) => _clear(),
  );
  ui.Image? _image, _old;
  Duration _last = Duration.zero;
  bool _visible = true;
  static const _meter = MethodChannel('lunote/session_level');
  bool _reactive = false, _reading = false, _unavailable = false;
  Duration _sampled = Duration.zero;
  double _target = 0;
  final _peak = ValueNotifier<double>(0);
  Future<void> _sample() async {
    _reading = true;
    try {
      final level = await _meter.invokeMethod<double>('peak');
      if (mounted && _reactive) _target = (level ?? 0).clamp(0.0, 1.0);
    } catch (_) {
      _unavailable = true;
    } finally {
      _reading = false;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resolve();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(AppleFluidBackdrop old) {
    super.didUpdateWidget(old);
    if (old.artUrl != widget.artUrl ||
        _resolution(old.options) != _resolution(widget.options)) {
      _resolve();
    }
    _sync();
  }

  int _resolution(AppleOptions o) => switch (o[AppleOption.background]) {
    4 => 0,
    3 => 3 + ((100 - o[AppleOption.blurRadius]) ~/ 5),
    _ => const [5, 8, 12][o[AppleOption.quality]],
  };
  void _resolve() {
    _stream?.removeListener(_listener);
    _stream = null;
    final n = _resolution(widget.options);
    if (widget.artUrl.isEmpty || n == 0) {
      _clear();
      return;
    }
    final source = buildCachedImageProvider(
      widget.artUrl,
      pWidth: 96,
      pHeight: 96,
    );
    _stream = ResizeImage(
      source,
      width: n,
      height: n,
      allowUpscaling: true,
    ).resolve(ImageConfiguration.empty)..addListener(_listener);
  }

  void _clear() {
    if (!mounted) return;
    _old?.dispose();
    _image?.dispose();
    _old = null;
    _image = null;
    setState(() {});
  }

  void _loaded(ImageInfo info, bool sync) {
    if (!mounted) {
      info.dispose();
      return;
    }
    _old?.dispose();
    _old = _image;
    _image = info.image;
    if (_old != null && !MediaQuery.disableAnimationsOf(context)) {
      _fade.forward(from: 0);
    } else {
      _fade.value = 1;
    }
    setState(() {});
  }

  void _sync() {
    final mode = widget.options[AppleOption.background];
    final move =
        mode == 0 || mode == 2 && widget.options.enabled(AppleOption.drift);
    _reactive =
        Platform.isWindows &&
        widget.options.enabled(AppleOption.reactive) &&
        (mode == 0 || mode == 2 || mode == 3);
    final run =
        _visible &&
        (move || _reactive) &&
        widget.isPlaying &&
        TickerMode.of(context) &&
        !MediaQuery.disableAnimationsOf(context);
    if (run && !_ticker.isActive) {
      _last = Duration.zero;
      _sampled = Duration.zero;
      _ticker.start();
    }
    if (!run && _ticker.isActive) _ticker.stop();
    if (!run || !_reactive) {
      _target = 0;
      _peak.value = 0;
    }
  }

  void _tick(Duration elapsed) {
    final dt = elapsed - _last;
    final fps = widget.options.fps;
    if (fps > 0 && dt.inMicroseconds + 500 < 1000000 / fps) return;
    _last = elapsed;
    if (_reactive && !_unavailable) {
      if (!_reading && (elapsed - _sampled).inMilliseconds >= 65) {
        _sampled = elapsed;
        _sample();
      }
      final k =
          1 -
          math.exp(
            -dt.inMicroseconds / (_target > _peak.value ? 60000 : 300000),
          );
      _peak.value += (_target - _peak.value) * k;
    }
    if (widget.options[AppleOption.background] == 0 ||
        widget.options[AppleOption.background] == 2 &&
            widget.options.enabled(AppleOption.drift)) {
      _phase.value += dt.inMicroseconds.clamp(0, 250000) / 1000000;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stream?.removeListener(_listener);
    _ticker.dispose();
    _fade.dispose();
    _phase.dispose();
    _peak.dispose();
    _image?.dispose();
    _old?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _Ambience(
        _phase,
        _peak,
        _fade,
        widget.options,
        widget.accentColor,
        _image,
        _old,
      ),
      size: Size.infinite,
    ),
  );
}

// Distort a tiny, filtered cover texture. Geometry is reused between frames;
// no full-window blur, per-frame widget rebuild or offscreen compositing.
class _Ambience extends CustomPainter {
  _Ambience(
    this.phase,
    this.peak,
    this.fade,
    this.options,
    this.accent,
    this.image,
    this.previous,
  ) : super(repaint: Listenable.merge([phase, peak, fade]));
  final ValueNotifier<double> phase, peak;
  final Animation<double> fade;
  final AppleOptions options;
  final Color accent;
  final ui.Image? image, previous;
  late final n = const [8, 14, 22][options[AppleOption.quality]];
  late final xy = Float32List(2 * (n + 1) * (n + 1));
  late final uv = Float32List(xy.length);
  late final indices = Uint16List.fromList([
    for (var y = 0; y < n; y++)
      for (var x = 0; x < n; x++)
        for (final d in [0, 1, n + 1, 1, n + 2, n + 1]) y * (n + 1) + x + d,
  ]);
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final mode = options[AppleOption.background];
    final t = phase.value * .24 + peak.value * .19;
    final base = HSLColor.fromColor(accent).withLightness(.28).toColor();
    canvas.drawRect(rect, Paint()..color = base);
    if (mode != 4) {
      if (mode == 2 || image == null) {
        canvas.drawRect(
          rect,
          Paint()
            ..shader = RadialGradient(
              center: Alignment(.75 * math.sin(t), .7 * math.cos(t)),
              radius: 1.3,
              colors: [accent, base, const Color(0xff101223)],
            ).createShader(rect),
        );
      }
      void texture(ui.Image img, double alpha) {
        if (mode == 3) {
          canvas.drawImageRect(
            img,
            Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
            rect,
            Paint()
              ..filterQuality = FilterQuality.high
              ..color = Colors.white.withValues(alpha: alpha),
          );
          return;
        }
        var i = 0;
        for (int y = 0; y <= n; y++) {
          final v = y / n;
          final a = .22 * math.sin(t + v * 5.1);
          for (int x = 0; x <= n; x++) {
            final u = x / n;
            xy[i] = u * size.width;
            uv[i++] =
                img.width *
                (.10 + .8 * u + a + .12 * math.cos(u * 4 - v * 3 - t * .7));
            xy[i] = v * size.height;
            uv[i++] =
                img.height *
                (.10 +
                    .8 * v +
                    .24 * math.sin(u * 4.5 - t * .81) +
                    .1 * math.cos(v * 5 + t));
          }
        }
        final vertices = ui.Vertices.raw(
          ui.VertexMode.triangles,
          xy,
          textureCoordinates: uv,
          indices: indices,
        );
        final shader = ui.ImageShader(
          img,
          TileMode.mirror,
          TileMode.mirror,
          Matrix4.identity().storage,
          filterQuality: FilterQuality.high,
        );
        canvas.drawVertices(
          vertices,
          BlendMode.srcOver,
          Paint()
            ..shader = shader
            ..color = Colors.white.withValues(alpha: alpha),
        );
        vertices.dispose();
        shader.dispose();
      }

      final strength = mode == 2 ? .32 : 1.0;
      if (previous != null && fade.value < 1) texture(previous!, strength);
      if (image != null) {
        texture(image!, strength * Curves.easeInOut.transform(fade.value));
      }
    }
    final dim = options[AppleOption.dim] / 100 - peak.value * .10;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.fromRGBO(8, 9, 17, .12 + dim),
            Color.fromRGBO(7, 8, 14, .30 + dim),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_Ambience old) =>
      old.image != image || old.accent != accent || old.options != options;
}

int? _cachedAppleThemeSeed;
ThemeData? _cachedAppleThemeData;

/// Builds the cohesive dark glass ThemeData used by Apple Music Now Playing mode.
/// Cached by seed ARGB so repeated builds avoid recomputing [ColorScheme.fromSeed].
ThemeData buildAppleNowPlayingTheme(Color accent) {
  final key = accent.toARGB32();
  if (_cachedAppleThemeSeed == key && _cachedAppleThemeData != null) {
    return _cachedAppleThemeData!;
  }
  final palette =
      ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: Colors.white,
        secondary: accent,
        onPrimary: const Color(0xFF141418),
        surface: Colors.transparent,
        onSurface: Colors.white,
        onSurfaceVariant: Colors.white70,
        secondaryContainer: const Color(0x26FFFFFF),
        onSecondaryContainer: Colors.white,
        primaryContainer: const Color(0x33FFFFFF),
        onPrimaryContainer: Colors.white,
        surfaceContainerHighest: const Color(0x28FFFFFF),
        outlineVariant: const Color(0x30FFFFFF),
      );
  final theme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: palette,
    fontFamily: 'NotoSansSC',
    sliderTheme: SliderThemeData(
      activeTrackColor: Colors.white,
      inactiveTrackColor: Colors.white24,
      thumbColor: Colors.white,
      overlayColor: Colors.white.withValues(alpha: 0.16),
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
    ),
  );
  _cachedAppleThemeSeed = key;
  _cachedAppleThemeData = theme;
  return theme;
}
