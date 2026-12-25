import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppleOption {
  view('显示内容', 0, ['全部', '仅封面', '仅歌词']),
  background('背景', 0, ['流体', '静态流体', '渐变', '模糊封面', '纯色']),
  quality('流体画质', 1, ['性能', '均衡', '精细']),
  rate('背景帧率', 2, ['5', '10', '30', '60', '跟随屏幕']),
  dim('背景暗化', 25),
  blurRadius('封面模糊', 60),
  drift('渐变缓慢漂移', 1),
  reactive('背景随音乐律动', 0),
  karaoke('逐字高亮', 1),
  roman('罗马音', 1),
  romanSweep('罗马音逐字', 1),
  preview('进度条歌词预览', 1),
  bold('原文加粗', 1),
  depth('歌词景深', 1),
  duet('对唱分列', 1),
  backgroundSize('和声字号', 0),
  duetSize('对唱字号', 2),
  alignment('当前行位置', 1, ['靠上', '居中']),
  scroll('滚动方式', 2, ['平滑', '轻微回弹', '逐行错开']),
  font('歌词字体', 0, ['默认', '系统', '思源黑体', '思源宋体', '微软雅黑', '苹方', '自定义顺序']),
  originalSize('原文字号', 3),
  translationSize('译文字号', 1),
  romanSize('罗马音字号', 1),
  offset('全局歌词偏移', 0);

  const AppleOption(this.label, this.initial, [this.labels = const []]);
  final String label;
  final int initial;
  final List<String> labels;
  int get min => this == offset
      ? -100
      : this == blurRadius
      ? 10
      : 0;
  int get max => labels.isNotEmpty
      ? labels.length - 1
      : switch (this) {
          offset || blurRadius => 100,
          dim => 60,
          originalSize ||
          translationSize ||
          romanSize ||
          backgroundSize ||
          duetSize => 6,
          _ => 1,
        };
}

class AppleOptions {
  const AppleOptions([this.values = const {}, this.fonts = const []]);
  final List<String> fonts;
  final Map<String, int> values;
  int operator [](AppleOption option) =>
      (values[option.name] ?? option.initial).clamp(option.min, option.max);
  bool enabled(AppleOption key) => this[key] != 0;
  String? get family => this[AppleOption.font] == 6
      ? fonts.firstOrNull
      : const [
          'NotoSansSC',
          null,
          'Source Han Sans SC',
          'Source Han Serif SC',
          'Microsoft YaHei',
          'PingFang SC',
        ][this[AppleOption.font]];
  int get fps => const [5, 10, 30, 60, 0][this[AppleOption.rate]];
  double scale(AppleOption key) => .70 + .10 * this[key];
  Duration offsetFor(String? id) => Duration(
    milliseconds: (this[AppleOption.offset] + (values['song:$id'] ?? 0)) * 100,
  );
}

final appleOptionsProvider =
    NotifierProvider<AppleOptionsController, AppleOptions>(
      AppleOptionsController.new,
    );

class AppleOptionsController extends Notifier<AppleOptions> {
  static const _key = 'apple_player_options_v1';
  static const _fontOrderKey = 'apple_font_order';
  static SharedPreferences? _prefs;
  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  @override
  AppleOptions build() {
    try {
      final raw = jsonDecode(_prefs?.getString(_key) ?? '{}') as Map;
      return AppleOptions(
        Map<String, int>.from(raw),
        _prefs?.getStringList(_fontOrderKey) ?? const [],
      );
    } catch (_) {
      return const AppleOptions();
    }
  }

  void set(AppleOption option, int value) => _save({
    ...state.values,
    option.name: value.clamp(option.min, option.max),
  });
  void songOffset(String id, int value) {
    final map = {...state.values};
    if (value == 0) {
      map.remove('song:$id');
    } else {
      map['song:$id'] = value.clamp(-100, 100);
    }
    _save(map);
  }

  void setFonts(List<String> fonts) {
    _prefs?.setStringList(_fontOrderKey, fonts);
    state = AppleOptions(state.values, List.unmodifiable(fonts));
  }

  void reset() => _save(
    Map.fromEntries(
      state.values.entries.where((e) => e.key.startsWith('song:')),
    ),
  );
  void _save(Map<String, int> values) {
    state = AppleOptions(values, state.fonts);
    _prefs?.setString(_key, jsonEncode(values));
  }
}
