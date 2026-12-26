import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mikazsukis_playlist/common/obs_overlay_service.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/core/motion/motion.dart';
import 'package:mikazsukis_playlist/widgets/cache_image.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';

class ObsOverlayPage extends ConsumerStatefulWidget {
  const ObsOverlayPage({super.key});

  @override
  ConsumerState<ObsOverlayPage> createState() => _ObsOverlayPageState();
}

class _ObsOverlayPageState extends ConsumerState<ObsOverlayPage> {
  final ObsOverlayService _service = ObsOverlayService();
  late final TextEditingController _portCtrl;

  static const _presetAccents = <(String, Color)>[
    ('翡翠绿', Color(0xFF1ED760)),
    ('樱花粉', Color(0xFFFF6B9D)),
    ('天际蓝', Color(0xFF38BDF8)),
    ('丁香紫', Color(0xFFA78BFA)),
    ('落日橙', Color(0xFFFB923C)),
    ('流光白', Color(0xFFFFFFFF)),
  ];

  @override
  void initState() {
    super.initState();
    _portCtrl = TextEditingController(text: '${_service.settings.port}');
    _service.addListener(_onServiceChanged);
    _service.init();
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    _portCtrl.dispose();
    super.dispose();
  }

  void _onServiceChanged() {
    if (!mounted) return;
    final currentPortText = '${_service.settings.port}';
    if (_portCtrl.text != currentPortText && !_portCtrl.selection.isValid) {
      _portCtrl.text = currentPortText;
    }
    setState(() {});
  }

  String _colorToHex(Color c) {
    final rgb = c.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  Color _parseHex(String hex) {
    return parseColorCode(hex) ?? const Color(0xFF1ED760);
  }

  Future<void> _applyPort() async {
    final parsed = int.tryParse(_portCtrl.text.trim());
    if (parsed == null || parsed < 1024 || parsed > 65535) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('请输入 1024 至 65535 之间的端口号'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final ok = await _service.updateSettings(
      _service.settings.copyWith(port: parsed),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '端口已更新为 $parsed'
              : (_service.lastError ?? '端口切换失败，请更换其他端口'),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _copyOverlayUrl() async {
    await Clipboard.setData(ClipboardData(text: _service.overlayUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已复制 OBS 浏览器源地址：${_service.overlayUrl}'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openPreviewInBrowser() async {
    if (!_service.isRunning) {
      final ok = await _service.setEnabled(true);
      if (!ok) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_service.lastError ?? '启动失败，请检查端口后重试'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
    }
    final url = _service.overlayUrl;
    try {
      if (!kIsWeb && Platform.isWindows) {
        await Process.start('explorer.exe', [url]);
      } else if (!kIsWeb && Platform.isMacOS) {
        await Process.start('open', [url]);
      } else if (!kIsWeb && Platform.isLinux) {
        await Process.start('xdg-open', [url]);
      } else {
        await _copyOverlayUrl();
      }
    } catch (_) {
      await _copyOverlayUrl();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = _service.settings;
    final t = _service.track;
    final accent = _parseHex(s.accentHex);
    final pageH = MediaQuery.sizeOf(context).width < 600 ? 12.0 : 20.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('OBS 直播歌词组件'),
        centerTitle: false,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          pageH,
          12,
          pageH,
          28 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          // Live visual preview card
          _LiveObsPreview(
            settings: s,
            track: t,
            accent: accent,
          ),
          const SizedBox(height: 16),

          // Enable & Connection Card
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '启用 OBS 直播组件',
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _service.isRunning
                                        ? cs.primaryContainer
                                        : cs.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    _service.isRunning
                                        ? (_service.connectedClients > 0
                                              ? '运行中 · 已连接 ${_service.connectedClients} 个画面'
                                              : '运行中')
                                        : '未开启',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: _service.isRunning
                                          ? cs.onPrimaryContainer
                                          : cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '开启后可在 OBS 添加「浏览器」源透明捕获封面、歌名与双语歌词，样式调节即时生效',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: s.enabled,
                        onChanged: (v) async {
                          final messenger = ScaffoldMessenger.of(context);
                          final ok = await _service.setEnabled(v);
                          if (!ok && mounted && _service.lastError != null) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(_service.lastError!),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                  if (_service.lastError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _service.lastError!,
                      style: TextStyle(
                        color: cs.error,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withAlpha(150),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.link_rounded, size: 18, color: cs.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SelectableText(
                            _service.overlayUrl,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: _copyOverlayUrl,
                        icon: const Icon(Icons.copy_rounded, size: 17),
                        label: const Text('复制 OBS 浏览器源地址'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _openPreviewInBrowser,
                        icon: const Icon(Icons.open_in_new_rounded, size: 17),
                        label: const Text('在独立窗口打开'),
                      ),
                      SizedBox(
                        width: 150,
                        child: TextField(
                          controller: _portCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(5),
                          ],
                          decoration: InputDecoration(
                            labelText: '本地端口',
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            suffixIcon: IconButton(
                              tooltip: '应用端口',
                              icon: const Icon(Icons.check_rounded, size: 18),
                              onPressed: _applyPort,
                            ),
                          ),
                          onSubmitted: (_) => _applyPort(),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'OBS 推荐宽高：${s.style.recommendedWidth} × ${s.style.recommendedHeight}（在 OBS 中点击「来源 → + → 浏览器」，粘贴上方地址并填入推荐宽高即可）',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Visual Style Presets Card
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '视觉效果样式',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '切换后 OBS 直播画面会实时平滑变换，无需刷新浏览器源',
                    style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: ObsOverlayStyle.values.map((style) {
                      final selected = s.style == style;
                      return SizedBox(
                        width: 210,
                        child: MotionPressScale(
                          pressedScale: 0.96,
                          scene: MotionScene.buttonFeedback,
                          child: Material(
                            animationDuration: const Duration(
                              milliseconds: 180,
                            ),
                            color: selected
                                ? cs.primaryContainer.withAlpha(185)
                                : cs.surfaceContainerLow,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                              side: BorderSide(
                                color: selected
                                    ? cs.primary
                                    : cs.outlineVariant.withAlpha(130),
                                width: selected ? 1.8 : 1,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: () => _service.updateSettings(
                                s.copyWith(style: style),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          _styleIcon(style),
                                          size: 20,
                                          color: selected
                                              ? cs.primary
                                              : cs.onSurfaceVariant,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            style.label,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                        if (selected)
                                          Icon(
                                            Icons.check_circle_rounded,
                                            size: 18,
                                            color: cs.primary,
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      style.description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: cs.onSurfaceVariant,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Display & Appearance Fine-Tuning Card
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
                  child: Text(
                    '画面细节调节',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.album_outlined),
                  title: const Text('显示专辑封面'),
                  subtitle: const Text('关闭后仅保留歌名与歌词信息'),
                  value: s.showCover,
                  onChanged: (v) =>
                      _service.updateSettings(s.copyWith(showCover: v)),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.translate_rounded),
                  title: const Text('显示双语歌词翻译'),
                  subtitle: const Text('同步展示原文歌词与中文翻译'),
                  value: s.showTranslation,
                  onChanged: (v) =>
                      _service.updateSettings(s.copyWith(showTranslation: v)),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.linear_scale_rounded),
                  title: const Text('显示播放进度条'),
                  subtitle: const Text('在卡片内显示当前时间与进度条'),
                  value: s.showProgress,
                  onChanged: (v) =>
                      _service.updateSettings(s.copyWith(showProgress: v)),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.visibility_off_outlined),
                  title: const Text('暂停时自动淡出隐藏'),
                  subtitle: const Text('停止播放音乐时自动隐藏直播组件，恢复播放时自动显现'),
                  value: s.hideWhenPaused,
                  onChanged: (v) =>
                      _service.updateSettings(s.copyWith(hideWhenPaused: v)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            '歌词字号',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const Spacer(),
                          Text('${s.fontSize.round()} px'),
                        ],
                      ),
                      Slider(
                        value: s.fontSize,
                        min: 14,
                        max: 34,
                        divisions: 20,
                        onChanged: (v) =>
                            _service.updateSettings(s.copyWith(fontSize: v)),
                      ),
                      Row(
                        children: [
                          const Text(
                            '卡片背景不透明度',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const Spacer(),
                          Text('${(s.bgOpacity * 100).round()}%'),
                        ],
                      ),
                      Slider(
                        value: s.bgOpacity,
                        min: 0.0,
                        max: 1.0,
                        divisions: 20,
                        onChanged: (v) =>
                            _service.updateSettings(s.copyWith(bgOpacity: v)),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '文字对齐方式',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Md3eConnectedButtonGroup<ObsTextAlign>(
                        selected: s.textAlign,
                        dense: true,
                        segments: ObsTextAlign.values
                            .map(
                              (align) => Md3eSegment<ObsTextAlign>(
                                value: align,
                                label: align.label,
                              ),
                            )
                            .toList(),
                        onSelected: (align) => _service.updateSettings(
                          s.copyWith(textAlign: align),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        '捕获背景模式',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Md3eConnectedButtonGroup<ObsBackgroundMode>(
                        selected: s.backgroundMode,
                        dense: true,
                        segments: ObsBackgroundMode.values
                            .map(
                              (mode) => Md3eSegment<ObsBackgroundMode>(
                                value: mode,
                                label: mode.label,
                              ),
                            )
                            .toList(),
                        onSelected: (mode) => _service.updateSettings(
                          s.copyWith(backgroundMode: mode),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          const Text(
                            '点缀高亮色',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () {
                              final themeColor = ref
                                  .read(appearanceProvider)
                                  .seedColor;
                              _service.updateSettings(
                                s.copyWith(
                                  accentHex: _colorToHex(themeColor),
                                ),
                              );
                            },
                            child: const Text('跟随当前主题色'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: _presetAccents.map((entry) {
                          final hex = _colorToHex(entry.$2);
                          final selected =
                              s.accentHex.toUpperCase() == hex.toUpperCase();
                          return MotionPressScale(
                            pressedScale: 0.90,
                            scene: MotionScene.buttonFeedback,
                            child: Tooltip(
                              message: entry.$1,
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: entry.$2,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: selected
                                        ? cs.onSurface
                                        : cs.outlineVariant,
                                    width: selected ? 2.5 : 1,
                                  ),
                                ),
                                child: Material(
                                  color: Colors.transparent,
                                  shape: const CircleBorder(),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: () => _service.updateSettings(
                                      s.copyWith(accentHex: hex),
                                    ),
                                    child: selected
                                        ? Icon(
                                            Icons.check_rounded,
                                            size: 16,
                                            color:
                                                entry.$2.computeLuminance() >
                                                    0.6
                                                ? Colors.black
                                                : Colors.white,
                                          )
                                        : null,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  IconData _styleIcon(ObsOverlayStyle style) => switch (style) {
        ObsOverlayStyle.vinyl => Icons.album_rounded,
        ObsOverlayStyle.glass => Icons.blur_on_rounded,
        ObsOverlayStyle.pill => Icons.short_text_rounded,
        ObsOverlayStyle.lyrics => Icons.subtitles_rounded,
        ObsOverlayStyle.neon => Icons.graphic_eq_rounded,
      };
}

class _LiveObsPreview extends StatelessWidget {
  final ObsOverlaySettings settings;
  final ObsTrackSnapshot track;
  final Color accent;

  const _LiveObsPreview({
    required this.settings,
    required this.track,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final title = track.hasTrack ? track.title : '春が灯り - When Spring Glows';
    final artist = track.hasTrack ? track.artist : '米津玄師';
    final lyric = track.lyric.isNotEmpty
        ? track.lyric
        : '探したよあなただけを こんなところにいたの';
    final trans = track.hasTrack
        ? track.translation
        : '我一直在寻找你 只寻找你 原来你就在这里啊';
    final progress = track.durationMs > 0
        ? (track.positionMs / track.durationMs).clamp(0.0, 1.0)
        : 0.42;

    final bgColor = switch (settings.backgroundMode) {
      ObsBackgroundMode.transparent => const Color(0xFF1A1C24),
      ObsBackgroundMode.chromaGreen => const Color(0xFF00FF00),
      ObsBackgroundMode.chromaBlue => const Color(0xFF0000FF),
    };

    final crossAlign = switch (settings.textAlign) {
      ObsTextAlign.left => CrossAxisAlignment.start,
      ObsTextAlign.center => CrossAxisAlignment.center,
      ObsTextAlign.right => CrossAxisAlignment.end,
    };
    final textAlign = switch (settings.textAlign) {
      ObsTextAlign.left => TextAlign.left,
      ObsTextAlign.center => TextAlign.center,
      ObsTextAlign.right => TextAlign.right,
    };

    final isVinyl = settings.style == ObsOverlayStyle.vinyl;
    final isPill = settings.style == ObsOverlayStyle.pill;
    final isLyricsOnly = settings.style == ObsOverlayStyle.lyrics;
    final isNeon = settings.style == ObsOverlayStyle.neon;

    final coverSize = isVinyl
        ? 92.0
        : (isPill ? 52.0 : (isLyricsOnly ? 30.0 : 84.0));

    final coverWidget = !settings.showCover
        ? const SizedBox.shrink()
        : Container(
            width: coverSize,
            height: coverSize,
            padding: isVinyl ? const EdgeInsets.all(14) : EdgeInsets.zero,
            decoration: BoxDecoration(
              shape: (isVinyl || isPill) ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: (isVinyl || isPill)
                  ? null
                  : BorderRadius.circular(isLyricsOnly ? 8 : 14),
              color: isVinyl ? const Color(0xFF14151A) : Colors.white12,
              border: Border.all(
                color: isNeon || isPill
                    ? accent
                    : Colors.white.withValues(alpha: 0.18),
                width: isNeon || isPill ? 1.8 : 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: isNeon
                      ? accent.withValues(alpha: 0.45)
                      : Colors.black.withValues(alpha: 0.45),
                  blurRadius: isNeon ? 16 : 12,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(
                (isVinyl || isPill) ? 999 : (isLyricsOnly ? 7 : 13),
              ),
              child: track.artUrl.isNotEmpty
                  ? CachedImage(
                      imageUrl: track.artUrl,
                      width: coverSize,
                      height: coverSize,
                      borderRadius: 0,
                      pWidth: 200,
                      pHeight: 200,
                    )
                  : Container(
                      color: accent.withValues(alpha: 0.28),
                      child: const Icon(
                        Icons.music_note_rounded,
                        color: Colors.white,
                      ),
                    ),
            ),
          );

    final infoColumn = Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: crossAlign,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: textAlign,
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: isPill || isLyricsOnly ? 13 : 16,
              shadows: const [Shadow(color: Colors.black87, blurRadius: 8)],
            ),
          ),
          if (!isPill) ...[
            const SizedBox(height: 2),
            Text(
              artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: textAlign,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                shadows: [Shadow(color: Colors.black87, blurRadius: 6)],
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            lyric,
            maxLines: isPill ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            textAlign: textAlign,
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: (settings.fontSize * (isPill ? 0.68 : 0.85)).clamp(
                12.0,
                24.0,
              ),
              shadows: const [Shadow(color: Colors.black, blurRadius: 10)],
            ),
          ),
          if (settings.showTranslation && trans.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              trans,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: textAlign,
              style: TextStyle(
                color: Colors.white70,
                fontWeight: FontWeight.w600,
                fontSize: (settings.fontSize * 0.6).clamp(11.0, 17.0),
                shadows: const [Shadow(color: Colors.black, blurRadius: 8)],
              ),
            ),
          ],
          if (settings.showProgress && !isPill) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                backgroundColor: Colors.white24,
                valueColor: AlwaysStoppedAnimation<Color>(accent),
              ),
            ),
          ],
        ],
      ),
    );

    final rowChildren = settings.textAlign == ObsTextAlign.right
        ? [infoColumn, if (settings.showCover) const SizedBox(width: 14), coverWidget]
        : [coverWidget, if (settings.showCover) const SizedBox(width: 14), infoColumn];

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(24),
          gradient: settings.backgroundMode == ObsBackgroundMode.transparent
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF1F2330), Color(0xFF12141C)],
                )
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '实时效果预览 · ${settings.style.label}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Spacer(),
                if (settings.hideWhenPaused && !track.playing)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      '当前已暂停（OBS 画面会自动淡出）',
                      style: TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  padding: isLyricsOnly
                      ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
                      : EdgeInsets.symmetric(
                          horizontal: isPill ? 16 : 18,
                          vertical: isPill ? 10 : 16,
                        ),
                  decoration: isLyricsOnly
                      ? null
                      : BoxDecoration(
                          color: Color.fromRGBO(
                            isNeon ? 10 : 14,
                            isNeon ? 11 : 16,
                            isNeon ? 18 : 22,
                            settings.bgOpacity,
                          ),
                          borderRadius: BorderRadius.circular(
                            isPill ? 999 : 22,
                          ),
                          border: Border.all(
                            color: isNeon
                                ? accent
                                : Colors.white.withValues(alpha: 0.16),
                            width: isNeon ? 1.5 : 1.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: isNeon
                                  ? accent.withValues(alpha: 0.35)
                                  : Colors.black.withValues(alpha: 0.38),
                              blurRadius: 20,
                            ),
                          ],
                        ),
                  child: Row(children: rowChildren),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
