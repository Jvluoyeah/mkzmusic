/// Global motion style preset for Lunote.
enum MotionStyle {
  natural('natural', '自然', '克制迅捷、无多余晃动，适合日常聆听与浏览'),
  fluid('fluid', '流体', '强化物理惯性与连续回弹，交互更具流动感');

  final String id;
  final String label;
  final String description;

  const MotionStyle(this.id, this.label, this.description);

  static MotionStyle fromId(String? id) {
    return MotionStyle.values.firstWhere(
      (e) => e.id == id,
      orElse: () => MotionStyle.natural,
    );
  }
}

/// Reduced-motion policy.
enum ReduceMotionMode {
  system('system', '跟随系统'),
  on('on', '开启'),
  off('off', '关闭');

  final String id;
  final String label;

  const ReduceMotionMode(this.id, this.label);

  static ReduceMotionMode fromId(String? id) {
    return ReduceMotionMode.values.firstWhere(
      (e) => e.id == id,
      orElse: () => ReduceMotionMode.system,
    );
  }
}

/// Semantic animation scenes mapped to tuned spring presets in [MotionPresets].
enum MotionScene {
  playerExpand,
  navSwitch,
  liquidGlass,
  cardExpand,
  buttonFeedback,
  favorite,
  dialog,
  gestureRelease,
}
