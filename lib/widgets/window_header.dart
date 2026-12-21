import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

class WindowHeader extends StatelessWidget {
  const WindowHeader({
    super.key,
    required this.child,
    this.enabled = true,
    this.mini = false,
  });
  final Widget child;
  final bool enabled, mini;

  @override
  Widget build(BuildContext context) {
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    if (!enabled || (!mac && defaultTargetPlatform != TargetPlatform.windows)) {
      return child;
    }
    if (mini) {
      return GestureDetector(
        onPanStart: (_) => windowManager.startDragging(),
        child: mac
            ? ColoredBox(
                color: Theme.of(context).canvasColor,
                child: Padding(
                  padding: const EdgeInsets.only(top: 28),
                  child: child,
                ),
              )
            : child,
      );
    }
    // Keep the drag recognizer behind search, sliders and clickable controls.
    return Stack(
      children: [
        const Positioned.fill(child: DragToMoveArea(child: SizedBox.expand())),
        // AppKit keeps the three window controls in the upper left corner.
        if (mac)
          Padding(padding: const EdgeInsets.only(left: 78), child: child)
        else
          child,
      ],
    );
  }
}

class WindowButtons extends StatefulWidget {
  const WindowButtons({super.key, this.mini = false});
  final bool mini;
  @override
  State<WindowButtons> createState() => _WindowButtonsState();
}

class _WindowButtonsState extends State<WindowButtons> with WindowListener {
  bool maximized = false;

  @override
  void initState() {
    super.initState();
    if (!widget.mini) {
      windowManager.addListener(this);
      _sync();
    }
  }

  Future<void> _sync() async {
    final value = await windowManager.isMaximized();
    if (mounted && value != maximized) setState(() => maximized = value);
  }

  @override
  void onWindowMaximize() => _sync();
  @override
  void onWindowUnmaximize() => _sync();

  @override
  void dispose() {
    if (!widget.mini) windowManager.removeListener(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget button(
      String label,
      IconData icon,
      VoidCallback action, {
      bool close = false,
    }) {
      return IconButton(
        tooltip: label,
        onPressed: action,
        icon: Icon(icon, size: close ? 18 : 15),
        style:
            IconButton.styleFrom(
              fixedSize: Size(widget.mini ? 32 : 38, widget.mini ? 28 : 34),
              minimumSize: Size.zero,
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: cs.onSurfaceVariant,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ).copyWith(
              backgroundColor: close
                  ? WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.hovered)
                          ? const Color(0xffc42b1c)
                          : Colors.transparent,
                    )
                  : null,
              foregroundColor: close
                  ? WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.hovered)
                          ? Colors.white
                          : cs.onSurfaceVariant,
                    )
                  : null,
            ),
      );
    }

    return Material(
      type: MaterialType.transparency,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!widget.mini)
            const SizedBox(height: 18, child: VerticalDivider(width: 24)),
          button('最小化', Icons.remove_rounded, () => windowManager.minimize()),
          if (!widget.mini)
            maximized
                ? button(
                    '还原',
                    Icons.filter_none_rounded,
                    () => windowManager.unmaximize(),
                  )
                : button(
                    '最大化',
                    Icons.crop_square_rounded,
                    () => windowManager.maximize(),
                  ),
          button(
            '关闭窗口',
            Icons.close_rounded,
            () => windowManager.close(),
            close: true,
          ),
        ],
      ),
    );
  }
}
