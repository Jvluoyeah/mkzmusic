import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:mikazsukis_playlist/core/motion/motion.dart';
import 'package:mikazsukis_playlist/widgets/color_picker.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';

enum _LyricColorTarget { played, unplayed }

const List<Color> _kQuickSwatchColors = [
  Color(0xFFFFFFFF),
  Color(0xFFEDE5FF),
  Color(0xFF9B72FF),
  Color(0xFF1ED760),
  Color(0xFF38BDF8),
  Color(0xFF3B82F6),
  Color(0xFFFFE59D),
  Color(0xFFFF6B6B),
  Color(0xFFEC4899),
  Color(0xFFF59E0B),
  Color(0xFFE2E8F0),
  Color(0xFF1E293B),
];

/// Desktop lyrics color scheme selector, played/unplayed solid & gradient
/// editor (with HSV wheel + HEX code), and live karaoke preview canvas.
class LyricColorPicker extends ConsumerStatefulWidget {
  const LyricColorPicker({super.key});

  @override
  ConsumerState<LyricColorPicker> createState() => _LyricColorPickerState();
}

class _LyricColorPickerState extends ConsumerState<LyricColorPicker> {
  _LyricColorTarget? _editing;
  double _previewProgress = 0.56;
  bool _previewLightWallpaper = false;

  void _toggleTarget(_LyricColorTarget target) {
    setState(() {
      _editing = _editing == target ? null : target;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final appearance = ref.watch(appearanceProvider);
    final notifier = ref.read(appearanceProvider.notifier);
    final effectiveSeed = appearance.followCoverColor
        ? cs.primary
        : appearance.seedColor;
    final resolved = appearance.resolveLyricColors(effectiveSeed);
    final isFollowTheme = resolved.isFollowTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '更改配色方案',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: isFollowTheme
                    ? cs.surfaceContainerHighest.withAlpha(isDark ? 150 : 190)
                    : cs.primaryContainer.withAlpha(isDark ? 140 : 185),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                isFollowTheme ? '跟随应用主题色' : '独立配色 · 不受主题影响',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: isFollowTheme
                      ? cs.onSurfaceVariant
                      : cs.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _PresetSelectorButton(
              currentId: appearance.lyricColorPresetId,
              currentLabel: appearance.lyricColorPresetName,
              resolved: resolved,
              themeSeed: effectiveSeed,
              onSelected: (id) async {
                await notifier.setLyricColorPreset(id);
              },
            ),
            _ColorRolePill(
              key: const ValueKey('lyric-color-played-btn'),
              label: '已播放',
              startColor: resolved.playedStartColor,
              endColor: resolved.playedEndColor,
              vertical: resolved.gradientVertical,
              active: _editing == _LyricColorTarget.played,
              onTap: () => _toggleTarget(_LyricColorTarget.played),
            ),
            _ColorRolePill(
              key: const ValueKey('lyric-color-unplayed-btn'),
              label: '未播放',
              startColor: resolved.unplayedStartColor,
              endColor: resolved.unplayedEndColor,
              vertical: resolved.gradientVertical,
              active: _editing == _LyricColorTarget.unplayed,
              onTap: () => _toggleTarget(_LyricColorTarget.unplayed),
            ),
            if (!isFollowTheme)
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
                onPressed: () =>
                    notifier.setLyricColorPreset(kLyricColorFollowTheme),
                icon: const Icon(Icons.restart_alt_rounded, size: 17),
                label: const Text('跟随主题'),
              ),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _editing == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: _ColorStudioCard(
                    target: _editing!,
                    resolved: resolved,
                    themeSeed: effectiveSeed,
                    onClose: () => setState(() => _editing = null),
                    onUpdate: ({
                      int? playedStart,
                      int? playedEnd,
                      bool? playedGradient,
                      int? unplayedStart,
                      int? unplayedEnd,
                      bool? unplayedGradient,
                      bool? gradientVertical,
                    }) {
                      notifier.setLyricCustomColors(
                        themeSeedSnapshot: effectiveSeed,
                        playedStart: playedStart,
                        playedEnd: playedEnd,
                        playedGradient: playedGradient,
                        unplayedStart: unplayedStart,
                        unplayedEnd: unplayedEnd,
                        unplayedGradient: unplayedGradient,
                        gradientVertical: gradientVertical,
                      );
                    },
                  ),
                ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Text(
              '预览',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '左右滑动可实时查看已播放与未播放过渡效果',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => setState(
                () => _previewLightWallpaper = !_previewLightWallpaper,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _previewLightWallpaper
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                      size: 14,
                      color: cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _previewLightWallpaper ? '浅色底' : '深色底',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _LyricLivePreviewCard(
          resolved: resolved,
          fontFamily: appearance.lyricFont,
          fontSize: appearance.activeFontSize,
          outlineArgb: appearance.lyricOutline,
          showTranslation: appearance.showLyricTranslation,
          progress: _previewProgress,
          lightWallpaper: _previewLightWallpaper,
          onProgressChanged: (v) => setState(() => _previewProgress = v),
        ),
      ],
    );
  }
}

class _PresetSelectorButton extends StatefulWidget {
  final String currentId;
  final String currentLabel;
  final ResolvedLyricColors resolved;
  final Color themeSeed;
  final ValueChanged<String> onSelected;

  const _PresetSelectorButton({
    required this.currentId,
    required this.currentLabel,
    required this.resolved,
    required this.themeSeed,
    required this.onSelected,
  });

  @override
  State<_PresetSelectorButton> createState() => _PresetSelectorButtonState();
}

class _PresetSelectorButtonState extends State<_PresetSelectorButton> {
  final GlobalKey _anchorKey = GlobalKey();
  bool _open = false;

  Future<void> _openMenu() async {
    final box = _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final anchor = box.localToGlobal(Offset(0, box.size.height + 2));
    setState(() => _open = true);
    final chosen = await showMd3eGlassMenu<String>(
      context: context,
      globalPosition: anchor,
      items: [
        for (final preset in kLyricColorPresets)
          _buildPresetEntry(preset),
      ],
    );
    if (mounted) setState(() => _open = false);
    if (chosen != null && mounted) {
      widget.onSelected(chosen);
    }
  }

  Md3eMenuItem<String> _buildPresetEntry(LyricColorPreset preset) {
    final colors = preset.isFollowTheme
        ? ResolvedLyricColors.fromThemeSeed(widget.themeSeed)
        : ResolvedLyricColors(
            playedStart: preset.playedStart,
            playedEnd: preset.playedGradient
                ? preset.playedEnd
                : preset.playedStart,
            unplayedStart: preset.unplayedStart,
            unplayedEnd: preset.unplayedGradient
                ? preset.unplayedEnd
                : preset.unplayedStart,
            gradientVertical: preset.gradientVertical,
            isFollowTheme: false,
          );
    final subtitle = preset.isFollowTheme
        ? '动态同步主题'
        : (colors.hasPlayedGradient || colors.hasUnplayedGradient)
        ? (colors.gradientVertical ? '上下渐变' : '左右渐变')
        : '经典纯色';
    return Md3eMenuItem<String>(
      value: preset.id,
      leading: _SplitColorSwatch(
        playedStart: colors.playedStartColor,
        playedEnd: colors.playedEndColor,
        unplayedStart: colors.unplayedStartColor,
        unplayedEnd: colors.unplayedEndColor,
        vertical: colors.gradientVertical,
        size: 20,
      ),
      label: preset.name,
      subtitle: subtitle,
      selected: preset.id == widget.currentId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return MotionPressScale(
      pressedScale: 0.94,
      scene: MotionScene.buttonFeedback,
      child: Tooltip(
        message: '选择桌面歌词配色预设',
        child: Material(
          key: _anchorKey,
          animationDuration: const Duration(milliseconds: 160),
          color: _open
              ? cs.primaryContainer.withAlpha(isDark ? 105 : 140)
              : (isDark
                    ? cs.surfaceContainerHigh
                    : cs.surfaceContainerLowest),
          shape: StadiumBorder(
            side: BorderSide(
              color: _open
                  ? cs.safePrimaryFill
                  : cs.outlineVariant.withAlpha(isDark ? 95 : 135),
              width: _open ? 1.5 : 1.0,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('lyric-color-preset-btn'),
            customBorder: const StadiumBorder(),
            onTap: _openMenu,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SplitColorSwatch(
                    playedStart: widget.resolved.playedStartColor,
                    playedEnd: widget.resolved.playedEndColor,
                    unplayedStart: widget.resolved.unplayedStartColor,
                    unplayedEnd: widget.resolved.unplayedEndColor,
                    vertical: widget.resolved.gradientVertical,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    widget.currentLabel,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: _open ? cs.accentInk : cs.onSurface,
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    curve: MotionCurves.effects,
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: _open ? cs.accentInk : cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorRolePill extends StatelessWidget {
  final String label;
  final Color startColor;
  final Color endColor;
  final bool vertical;
  final bool active;
  final VoidCallback onTap;

  const _ColorRolePill({
    super.key,
    required this.label,
    required this.startColor,
    required this.endColor,
    required this.vertical,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isGradient = startColor.toARGB32() != endColor.toARGB32();

    return MotionPressScale(
      pressedScale: 0.94,
      scene: MotionScene.buttonFeedback,
      child: Material(
        animationDuration: const Duration(milliseconds: 160),
        color: active
            ? cs.primaryContainer.withAlpha(isDark ? 120 : 145)
            : (isDark
                  ? cs.surfaceContainerHigh
                  : cs.surfaceContainerLowest),
        shape: StadiumBorder(
          side: BorderSide(
            color: active
                ? cs.safePrimaryFill
                : cs.outlineVariant.withAlpha(isDark ? 95 : 135),
            width: active ? 1.6 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ColorPatch(
                  startColor: startColor,
                  endColor: endColor,
                  vertical: vertical,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: active ? cs.accentInk : cs.onSurface,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  isGradient ? '渐变' : colorCode(startColor),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: active
                        ? cs.onPrimaryContainer.withAlpha(210)
                        : cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorStudioCard extends StatelessWidget {
  final _LyricColorTarget target;
  final ResolvedLyricColors resolved;
  final Color themeSeed;
  final VoidCallback onClose;
  final void Function({
    int? playedStart,
    int? playedEnd,
    bool? playedGradient,
    int? unplayedStart,
    int? unplayedEnd,
    bool? unplayedGradient,
    bool? gradientVertical,
  })
  onUpdate;

  const _ColorStudioCard({
    required this.target,
    required this.resolved,
    required this.themeSeed,
    required this.onClose,
    required this.onUpdate,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isPlayed = target == _LyricColorTarget.played;
    final roleTitle = isPlayed ? '已播放歌词颜色' : '未播放歌词颜色';
    final startColor = isPlayed
        ? resolved.playedStartColor
        : resolved.unplayedStartColor;
    final endColor = isPlayed
        ? resolved.playedEndColor
        : resolved.unplayedEndColor;
    final isGradient = isPlayed
        ? resolved.hasPlayedGradient
        : resolved.hasUnplayedGradient;

    void setStart(Color c) {
      final argb = c.toARGB32();
      if (isPlayed) {
        onUpdate(
          playedStart: argb,
          playedEnd: isGradient ? null : argb,
        );
      } else {
        onUpdate(
          unplayedStart: argb,
          unplayedEnd: isGradient ? null : argb,
        );
      }
    }

    void setEnd(Color c) {
      final argb = c.toARGB32();
      if (isPlayed) {
        onUpdate(playedEnd: argb, playedGradient: true);
      } else {
        onUpdate(unplayedEnd: argb, unplayedGradient: true);
      }
    }

    void toggleGradient(bool enable) {
      if (enable == isGradient) return;
      if (enable) {
        // Pick a harmonious partner stop if both stops currently match.
        final partner = _deriveGradientPartner(startColor);
        if (isPlayed) {
          onUpdate(
            playedGradient: true,
            playedStart: startColor.toARGB32(),
            playedEnd: endColor.toARGB32() == startColor.toARGB32()
                ? partner.toARGB32()
                : endColor.toARGB32(),
          );
        } else {
          onUpdate(
            unplayedGradient: true,
            unplayedStart: startColor.toARGB32(),
            unplayedEnd: endColor.toARGB32() == startColor.toARGB32()
                ? partner.toARGB32()
                : endColor.toARGB32(),
          );
        }
      } else {
        if (isPlayed) {
          onUpdate(playedGradient: false, playedEnd: startColor.toARGB32());
        } else {
          onUpdate(
            unplayedGradient: false,
            unplayedEnd: startColor.toARGB32(),
          );
        }
      }
    }

    void swapStops() {
      if (!isGradient) return;
      if (isPlayed) {
        onUpdate(
          playedStart: endColor.toARGB32(),
          playedEnd: startColor.toARGB32(),
          playedGradient: true,
        );
      } else {
        onUpdate(
          unplayedStart: endColor.toARGB32(),
          unplayedEnd: startColor.toARGB32(),
          unplayedGradient: true,
        );
      }
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark
            ? cs.surfaceContainerLow
            : cs.surfaceContainerLowest.withAlpha(235),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: cs.outlineVariant.withAlpha(isDark ? 85 : 120),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _ColorPatch(
                startColor: startColor,
                endColor: endColor,
                vertical: resolved.gradientVertical,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  roleTitle,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: '收起配色面板',
                visualDensity: VisualDensity.compact,
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Md3eChoicePill(
                label: '纯色',
                selected: !isGradient,
                onTap: () => toggleGradient(false),
              ),
              Md3eChoicePill(
                label: '渐变',
                selected: isGradient,
                onTap: () => toggleGradient(true),
              ),
              if (isGradient) ...[
                const SizedBox(width: 4),
                Md3eChoicePill(
                  label: '上下渐变',
                  selected: resolved.gradientVertical,
                  onTap: () => onUpdate(gradientVertical: true),
                ),
                Md3eChoicePill(
                  label: '左右渐变',
                  selected: !resolved.gradientVertical,
                  onTap: () => onUpdate(gradientVertical: false),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                  onPressed: swapStops,
                  icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                  label: const Text('互换'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 420;
              final startTile = _HexColorStopTile(
                key: ValueKey('stop-${target.name}-start'),
                label: isGradient ? '起始色' : '颜色',
                dialogTitle: isGradient ? '$roleTitle · 起始色' : roleTitle,
                color: startColor,
                onChanged: setStart,
              );
              if (!isGradient) return startTile;
              final endTile = _HexColorStopTile(
                key: ValueKey('stop-${target.name}-end'),
                label: '结束色',
                dialogTitle: '$roleTitle · 结束色',
                color: endColor,
                onChanged: setEnd,
              );
              if (narrow) {
                return Column(
                  children: [
                    startTile,
                    const SizedBox(height: 10),
                    endTile,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: startTile),
                  const SizedBox(width: 10),
                  Expanded(child: endTile),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Text(
            isGradient ? '快捷色板（点击应用为起始色，长按或右键应用为结束色）' : '快捷色板',
            style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final swatch in _kQuickSwatchColors)
                MotionPressScale(
                  pressedScale: 0.88,
                  scene: MotionScene.buttonFeedback,
                  child: GestureDetector(
                    onSecondaryTap: isGradient ? () => setEnd(swatch) : null,
                    onLongPress: isGradient ? () => setEnd(swatch) : null,
                    child: Tooltip(
                      message:
                          '${colorCode(swatch)}${isGradient ? '（点击设起始色，长按/右键设结束色）' : ''}',
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: swatch,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: swatch.toARGB32() == startColor.toARGB32()
                                ? cs.safePrimaryFill
                                : cs.outlineVariant,
                            width: swatch.toARGB32() == startColor.toARGB32()
                                ? 2.2
                                : 1.0,
                          ),
                        ),
                        child: Material(
                          color: Colors.transparent,
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => setStart(swatch),
                            child: swatch.toARGB32() == startColor.toARGB32()
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 14,
                                    color: contrastingInk(swatch),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static Color _deriveGradientPartner(Color base) {
    final hsl = HSLColor.fromColor(base);
    if (hsl.lightness > 0.72) {
      return hsl
          .withLightness((hsl.lightness - 0.24).clamp(0.25, 0.85))
          .withSaturation((hsl.saturation + 0.25).clamp(0.25, 0.95))
          .toColor();
    }
    return hsl
        .withLightness((hsl.lightness + 0.26).clamp(0.45, 0.94))
        .withHue((hsl.hue + 22) % 360)
        .toColor();
  }
}

class _HexColorStopTile extends StatefulWidget {
  final String label;
  final String dialogTitle;
  final Color color;
  final ValueChanged<Color> onChanged;

  const _HexColorStopTile({
    super.key,
    required this.label,
    required this.dialogTitle,
    required this.color,
    required this.onChanged,
  });

  @override
  State<_HexColorStopTile> createState() => _HexColorStopTileState();
}

class _HexColorStopTileState extends State<_HexColorStopTile> {
  late final TextEditingController _controller = TextEditingController(
    text: colorCode(widget.color),
  );
  final FocusNode _focusNode = FocusNode();
  bool _valid = true;

  @override
  void didUpdateWidget(covariant _HexColorStopTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.color.toARGB32() != widget.color.toARGB32()) {
      final parsed = parseColorCode(_controller.text);
      if (!_focusNode.hasFocus ||
          parsed == null ||
          parsed.toARGB32() != widget.color.toARGB32()) {
        _controller.text = colorCode(widget.color);
        _valid = true;
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _openWheel() async {
    final picked = await pickAppColor(
      context,
      widget.color,
      title: widget.dialogTitle,
    );
    if (picked != null && mounted) {
      widget.onChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isDark
            ? cs.surfaceContainerHigh.withAlpha(150)
            : cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _valid
              ? cs.outlineVariant.withAlpha(isDark ? 75 : 105)
              : cs.error,
        ),
      ),
      child: Row(
        children: [
          MotionPressScale(
            pressedScale: 0.92,
            scene: MotionScene.buttonFeedback,
            child: Tooltip(
              message: '打开色盘选择${widget.label}',
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: cs.outline.withAlpha(140),
                    width: 1.2,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: _openWheel,
                    child: Icon(
                      Icons.color_lens_outlined,
                      size: 16,
                      color: contrastingInk(widget.color).withAlpha(210),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  autocorrect: false,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 4),
                    border: InputBorder.none,
                    hintText: '#9B72FF',
                    errorText: _valid ? null : '无效色码',
                  ),
                  onChanged: (value) {
                    final parsed = parseColorCode(value);
                    setState(() => _valid = parsed != null);
                    if (parsed != null) {
                      widget.onChanged(parsed);
                    }
                  },
                ),
              ],
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: _openWheel,
            child: const Text('色盘'),
          ),
        ],
      ),
    );
  }
}

class _ColorPatch extends StatelessWidget {
  final Color startColor;
  final Color endColor;
  final bool vertical;
  final double size;

  const _ColorPatch({
    required this.startColor,
    required this.endColor,
    required this.vertical,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final isGradient = startColor.toARGB32() != endColor.toARGB32();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isGradient ? null : startColor,
        gradient: isGradient
            ? LinearGradient(
                begin: vertical ? Alignment.topCenter : Alignment.centerLeft,
                end: vertical ? Alignment.bottomCenter : Alignment.centerRight,
                colors: [startColor, endColor],
              )
            : null,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withAlpha(145),
        ),
      ),
    );
  }
}

class _SplitColorSwatch extends StatelessWidget {
  final Color playedStart;
  final Color playedEnd;
  final Color unplayedStart;
  final Color unplayedEnd;
  final bool vertical;
  final double size;

  const _SplitColorSwatch({
    required this.playedStart,
    required this.playedEnd,
    required this.unplayedStart,
    required this.unplayedEnd,
    required this.vertical,
    this.size = 18,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withAlpha(145),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Row(
          children: [
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: vertical
                        ? Alignment.topCenter
                        : Alignment.centerLeft,
                    end: vertical
                        ? Alignment.bottomCenter
                        : Alignment.centerRight,
                    colors: [playedStart, playedEnd],
                  ),
                ),
                child: const SizedBox.expand(),
              ),
            ),
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: vertical
                        ? Alignment.topCenter
                        : Alignment.centerLeft,
                    end: vertical
                        ? Alignment.bottomCenter
                        : Alignment.centerRight,
                    colors: [unplayedStart, unplayedEnd],
                  ),
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LyricLivePreviewCard extends StatelessWidget {
  final ResolvedLyricColors resolved;
  final String fontFamily;
  final double fontSize;
  final int outlineArgb;
  final bool showTranslation;
  final double progress;
  final bool lightWallpaper;
  final ValueChanged<double> onProgressChanged;

  const _LyricLivePreviewCard({
    required this.resolved,
    required this.fontFamily,
    required this.fontSize,
    required this.outlineArgb,
    required this.showTranslation,
    required this.progress,
    required this.lightWallpaper,
    required this.onProgressChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final previewSize = fontSize.clamp(20.0, 32.0);
    final transSize = (previewSize * 0.56).clamp(12.5, 18.0);
    final effectiveFont =
        (!Platform.isWindows && fontFamily == 'Microsoft YaHei UI') ||
                fontFamily == 'Sans' ||
                fontFamily == 'sans-serif'
            ? null
            : fontFamily;
    final previewWeight = switch (fontFamily) {
      'sans-serif-thin' => FontWeight.w200,
      'sans-serif-light' || 'sans-serif-condensed-light' => FontWeight.w300,
      'sans-serif-medium' => FontWeight.w500,
      'sans-serif-black' => FontWeight.w900,
      _ => FontWeight.w700,
    };
    final previewFontStyle =
        fontFamily == 'cursive' ? FontStyle.italic : FontStyle.normal;

    return LayoutBuilder(
      builder: (context, constraints) {
        void scrub(double dx) {
          if (constraints.maxWidth <= 0) return;
          onProgressChanged((dx / constraints.maxWidth).clamp(0.0, 1.0));
        }

        return MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          child: GestureDetector(
            key: const ValueKey('lyric-color-preview'),
            onTapDown: (d) => scrub(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => scrub(d.localPosition.dx),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: double.infinity,
                constraints: BoxConstraints(
                  minHeight: showTranslation ? 114 : 94,
                ),
                decoration: BoxDecoration(
                  gradient: lightWallpaper
                      ? const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFFEAF0F9), Color(0xFFD5E1F0)],
                        )
                      : const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF1A1C24), Color(0xFF12131A)],
                        ),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: lightWallpaper
                        ? cs.outlineVariant.withAlpha(140)
                        : Colors.white.withAlpha(24),
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 18,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _OutlinedKaraokeText(
                            text: '春が灯り · 当春光点亮',
                            fontFamily: effectiveFont,
                            fontSize: previewSize,
                            fontWeight: previewWeight,
                            fontStyle: previewFontStyle,
                            outlineArgb: outlineArgb,
                            outlineWidth: (previewSize * 0.085).clamp(
                              1.5,
                              2.35,
                            ),
                            unplayedStart: resolved.unplayedStartColor,
                            unplayedEnd: resolved.unplayedEndColor,
                            playedStart: resolved.playedStartColor,
                            playedEnd: resolved.playedEndColor,
                            gradientVertical: resolved.gradientVertical,
                            progress: progress,
                          ),
                          if (showTranslation) ...[
                            const SizedBox(height: 6),
                            _OutlinedKaraokeText(
                              text: 'When Spring Glows',
                              fontFamily: effectiveFont,
                              fontSize: transSize,
                              fontWeight: FontWeight.w600,
                              fontStyle: previewFontStyle,
                              outlineArgb: outlineArgb,
                              outlineWidth: (transSize * 0.075).clamp(
                                1.15,
                                1.8,
                              ),
                              unplayedStart: resolved.unplayedStartColor
                                  .withValues(
                                    alpha:
                                        resolved.unplayedStartColor.a * 0.90,
                                  ),
                              unplayedEnd: resolved.unplayedEndColor.withValues(
                                alpha: resolved.unplayedEndColor.a * 0.90,
                              ),
                              playedStart: resolved.unplayedStartColor,
                              playedEnd: resolved.unplayedEndColor,
                              gradientVertical: resolved.gradientVertical,
                              progress: 0.0,
                            ),
                          ],
                        ],
                      ),
                    ),
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 8,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: SizedBox(
                          height: 3,
                          child: Stack(
                            children: [
                              Container(
                                color: (lightWallpaper
                                        ? Colors.black
                                        : Colors.white)
                                    .withAlpha(26),
                              ),
                              FractionallySizedBox(
                                widthFactor: progress,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        resolved.playedStartColor,
                                        resolved.playedEndColor,
                                      ],
                                    ),
                                  ),
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            ],
                          ),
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
}

class _OutlinedKaraokeText extends StatelessWidget {
  final String text;
  final String? fontFamily;
  final double fontSize;
  final FontWeight fontWeight;
  final FontStyle fontStyle;
  final int outlineArgb;
  final double outlineWidth;
  final Color unplayedStart;
  final Color unplayedEnd;
  final Color playedStart;
  final Color playedEnd;
  final bool gradientVertical;
  final double progress;

  const _OutlinedKaraokeText({
    required this.text,
    required this.fontFamily,
    required this.fontSize,
    required this.fontWeight,
    this.fontStyle = FontStyle.normal,
    required this.outlineArgb,
    required this.outlineWidth,
    required this.unplayedStart,
    required this.unplayedEnd,
    required this.playedStart,
    required this.playedEnd,
    required this.gradientVertical,
    required this.progress,
  });

  Widget _filledLayer(Color start, Color end) {
    final style = TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontStyle: fontStyle,
      height: 1.25,
      color: start.toARGB32() == end.toARGB32() ? start : Colors.white,
    );
    final widget = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: style,
    );
    if (start.toARGB32() == end.toARGB32()) return widget;
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: gradientVertical ? Alignment.topCenter : Alignment.centerLeft,
        end: gradientVertical ? Alignment.bottomCenter : Alignment.centerRight,
        colors: [start, end],
      ).createShader(bounds),
      child: widget,
    );
  }

  @override
  Widget build(BuildContext context) {
    final calibrated = calibrateLyricOutline(outlineArgb, outlineWidth);
    final hasOutline = calibrated.hasOutline;
    final shadowAlpha = (calibrated.shadowOpacity * 255).round().clamp(0, 255);
    return Stack(
      alignment: Alignment.center,
      children: [
        // Drop shadow + calibrated stroke outline layer
        Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: fontSize,
            fontWeight: fontWeight,
            fontStyle: fontStyle,
            height: 1.25,
            foreground: hasOutline
                ? (Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = calibrated.strokeWidth
                    ..strokeJoin = StrokeJoin.round
                    ..color = calibrated.color)
                : null,
            color: hasOutline ? null : Colors.transparent,
            shadows: [
              Shadow(
                offset: const Offset(1.1, 1.4),
                blurRadius: 3.0,
                color: Color.fromARGB(shadowAlpha, 0, 0, 0),
              ),
            ],
          ),
        ),
        // Unplayed fill layer (clipped to unplayed tail when sweeping to avoid double-composite fringe)
        if (progress > 0.005)
          ClipRect(
            clipper: _HorizontalSweepClipper(progress, invert: true),
            child: _filledLayer(unplayedStart, unplayedEnd),
          )
        else
          _filledLayer(unplayedStart, unplayedEnd),
        // Played karaoke sweep layer (same layout bounds, clipped horizontally)
        if (progress > 0.005)
          ClipRect(
            clipper: _HorizontalSweepClipper(progress),
            child: _filledLayer(playedStart, playedEnd),
          ),
      ],
    );
  }
}

class _HorizontalSweepClipper extends CustomClipper<Rect> {
  final double progress;
  final bool invert;
  const _HorizontalSweepClipper(this.progress, {this.invert = false});

  @override
  Rect getClip(Size size) {
    final split = size.width * progress.clamp(0.0, 1.0);
    return invert
        ? Rect.fromLTWH(split, 0, size.width - split, size.height)
        : Rect.fromLTWH(0, 0, split, size.height);
  }

  @override
  bool shouldReclip(covariant _HorizontalSweepClipper oldClipper) =>
      oldClipper.progress != progress || oldClipper.invert != invert;
}
