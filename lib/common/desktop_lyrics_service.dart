import 'package:mikazsukis_playlist/common/app_name.dart';
import 'dart:async';
import 'lyric_look.dart';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:mikazsukis_playlist/common/lyric_line.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/platform_channels.dart';
import 'package:mikazsukis_playlist/common/theme_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show StringCharacters;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _visualTextWeight(String text) {
  var weight = 0.0;
  for (final rune in text.runes) {
    if (rune <= 0x20) {
      weight += 0.45;
    } else if (rune <= 0x7E) {
      weight += 1.0;
    } else {
      weight += 2.0;
    }
  }
  return weight > 0 ? weight : 0.5;
}

/// Computes normalized `0.0..1.0` karaoke sweep progress for a desktop /
/// floating lyric line, preferring exact word-by-word (`yrc`) timestamps when
/// available and avoiding over-stretching plain LRC lines across long
/// instrumental breaks.
@visibleForTesting
double computeDesktopLyricProgress(
  LyricLine line,
  Duration position, {
  Duration? nextTimestamp,
  Duration songDuration = Duration.zero,
}) {
  final posMs = position.inMilliseconds;
  if (line.words.isNotEmpty) {
    var totalWeight = 0.0;
    var filledWeight = 0.0;
    for (final word in line.words) {
      final w = _visualTextWeight(word.text);
      totalWeight += w;
      if (posMs <= word.startMs) continue;
      if (word.durationMs <= 0) {
        filledWeight += w;
      } else {
        final frac = ((posMs - word.startMs) / word.durationMs).clamp(0.0, 1.0);
        filledWeight += w * frac;
      }
    }
    if (totalWeight <= 0) return 0.0;
    return (filledWeight / totalWeight).clamp(0.0, 1.0);
  }

  final startMs = line.timestamp.inMilliseconds;
  if (posMs <= startMs) return 0.0;
  final nextMs = (nextTimestamp != null && nextTimestamp > line.timestamp)
      ? nextTimestamp.inMilliseconds
      : (songDuration > line.timestamp
            ? songDuration.inMilliseconds
            : startMs + 5000);
  final gap = nextMs - startMs;
  final spanMs = (gap > 0 && gap <= 12000)
      ? gap.clamp(400, 12000)
      : (line.text.runes.length * 270).clamp(1600, 6500);
  return ((posMs - startMs) / spanMs).clamp(0.0, 1.0);
}

enum VerticalLyricRunKind { upright, rotatedPunct, sideways, space }

class VerticalLyricRun {
  final String text;
  final VerticalLyricRunKind kind;

  const VerticalLyricRun(this.text, this.kind);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VerticalLyricRun && text == other.text && kind == other.kind;

  @override
  int get hashCode => Object.hash(text, kind);

  @override
  String toString() => 'VerticalLyricRun(${kind.name}, "$text")';
}

bool _isVerticalSpaceCodePoint(int cp) =>
    cp == 0x20 || cp == 0x09 || cp == 0x3000;

bool _isVerticalRotatedPunct(int cp) =>
    cp == 0x30FC || // Katakana-Hiragana prolonged sound mark
    cp == 0x2013 || // en dash
    cp == 0x2014 || // em dash
    cp == 0x2015 || // horizontal bar
    cp == 0x2026 || // horizontal ellipsis
    cp == 0x22EF || // midline horizontal ellipsis
    cp == 0x301C || // wave dash
    cp == 0xFF5E || // fullwidth tilde
    cp == 0xFF0D || // fullwidth hyphen-minus
    (cp >= 0x3008 && cp <= 0x3011) || // CJK angle/corner/lenticular brackets
    (cp >= 0x3014 && cp <= 0x301B) || // CJK tortoise/white brackets
    cp == 0xFF08 ||
    cp == 0xFF09 ||
    cp == 0xFF1C ||
    cp == 0xFF1E ||
    cp == 0xFF3B ||
    cp == 0xFF3D ||
    cp == 0xFF5B ||
    cp == 0xFF5D;

bool _isVerticalSidewaysCodePoint(int cp) =>
    (cp >= 0x21 && cp <= 0x7E) || // ASCII printable Latin, digits, half-width punct
    (cp >= 0x00A1 && cp <= 0x024F && cp != 0x00B7) || // Latin-1 / Extended (keep middle dot upright)
    (cp >= 0x0370 && cp <= 0x04FF) || // Greek & Cyrillic
    (cp >= 0x2018 && cp <= 0x201F); // typographic quotes

/// Segments a lyric line (either raw or `\n`-delimited from
/// [DesktopLyricsService.column]) into mixed vertical runs matching standard
/// vertical typography: CJK/Kana/Hangul stay upright, vertical CJK punctuation
/// rotates 90° clockwise, and contiguous Latin/digit words form single 90°
/// clockwise sideways runs.
@visibleForTesting
List<VerticalLyricRun> segmentVerticalLyricRuns(String text) {
  final graphemes = text.contains('\n')
      ? text.split('\n').where((g) => g.isNotEmpty).toList()
      : text.replaceAll(RegExp(r'[\r\n]+'), ' ').trim().characters.toList();
  if (graphemes.isEmpty) return const [];

  VerticalLyricRunKind classify(String g) {
    final cp = g.runes.first;
    if (_isVerticalSpaceCodePoint(cp)) return VerticalLyricRunKind.space;
    if (_isVerticalRotatedPunct(cp)) return VerticalLyricRunKind.rotatedPunct;
    if (_isVerticalSidewaysCodePoint(cp)) return VerticalLyricRunKind.sideways;
    return VerticalLyricRunKind.upright;
  }

  final rawKinds = [for (final g in graphemes) classify(g)];
  final runs = <VerticalLyricRun>[];
  var i = 0;
  while (i < graphemes.length) {
    final kind = rawKinds[i];
    if (kind == VerticalLyricRunKind.space) {
      while (i < graphemes.length && rawKinds[i] == VerticalLyricRunKind.space) {
        i++;
      }
      if (runs.isNotEmpty && i < graphemes.length) {
        runs.add(const VerticalLyricRun(' ', VerticalLyricRunKind.space));
      }
      continue;
    }
    if (kind == VerticalLyricRunKind.sideways) {
      final buf = StringBuffer(graphemes[i]);
      i++;
      while (i < graphemes.length) {
        if (rawKinds[i] == VerticalLyricRunKind.sideways) {
          buf.write(graphemes[i]);
          i++;
        } else if (rawKinds[i] == VerticalLyricRunKind.space) {
          var look = i;
          while (look < graphemes.length &&
              rawKinds[look] == VerticalLyricRunKind.space) {
            look++;
          }
          if (look < graphemes.length &&
              rawKinds[look] == VerticalLyricRunKind.sideways) {
            buf.write(' ');
            i = look;
          } else {
            break;
          }
        } else {
          break;
        }
      }
      runs.add(VerticalLyricRun(buf.toString(), VerticalLyricRunKind.sideways));
      continue;
    }
    runs.add(VerticalLyricRun(graphemes[i], kind));
    i++;
  }
  return runs;
}

class DesktopLyricsService {
  DesktopLyricsService._internal();
  static final DesktopLyricsService _instance =
      DesktopLyricsService._internal();
  factory DesktopLyricsService() => _instance;

  static const MethodChannel _channel = DesktopLyricsChannel.channel;
  static const _kVerticalX = 'desktop_lyrics_vertical_x';
  static const _kVerticalY = 'desktop_lyrics_vertical_y';
  static String column(String text) =>
      text.replaceAll(RegExp(r'[\r\n]+'), ' ').trim().characters.join('\n');

  List<String>? _cachedFonts;

  Future<String?> pickSystemFont(String currentFont) async {
    if (kIsWeb || !Platform.isLinux) return null;
    try {
      return await _channel.invokeMethod<String>(
        DesktopLyricsChannel.pickFont,
        currentFont,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<List<String>> systemFonts() async {
    if (_cachedFonts != null && _cachedFonts!.isNotEmpty) {
      return _cachedFonts!;
    }
    if (!kIsWeb && Platform.isLinux) {
      try {
        final result = await Process.run(
          'fc-list',
          const [':', 'family'],
        ).timeout(const Duration(seconds: 3));
        if (result.exitCode == 0 && result.stdout is String) {
          final names = <String>{'Sans', 'Serif', 'Monospace'};
          for (final line in (result.stdout as String).split('\n')) {
            for (final part in line.split(',')) {
              final name = part.trim();
              if (name.isNotEmpty) names.add(name);
            }
          }
          final sorted = names.toList()..sort();
          _cachedFonts = sorted;
          return sorted;
        }
      } catch (_) {
        // Fall through to built-in Linux font defaults.
      }
      return _cachedFonts = const [
        'Sans',
        'Serif',
        'Monospace',
        'Noto Sans CJK SC',
        'WenQuanYi Micro Hei',
        'DejaVu Sans',
      ];
    }
    try {
      final names = await _channel.invokeListMethod<String>(
        DesktopLyricsChannel.listFonts,
      );
      if (names != null && names.isNotEmpty) {
        final sorted = names.toSet().toList()..sort();
        _cachedFonts = sorted;
        return sorted;
      }
    } on PlatformException {
      // Keep built-in choices available on older platform runners.
    } on MissingPluginException {
      // Keep built-in choices available in tests or unsupported runners.
    }
    return Platform.isAndroid
        ? ['sans-serif', 'serif', 'monospace']
        : ['Microsoft YaHei UI', 'SimSun', 'SimHei', 'KaiTi'];
  }

  static const _kTaskbarX = 'desktop_lyrics_taskbar_x';
  static const _kPosX = 'desktop_lyrics_pos_x';
  static const _kPosY = 'desktop_lyrics_pos_y';

  bool _linuxSupported = false;
  String _linuxBackend = 'none';
  final ValueNotifier<bool> supportChanged = ValueNotifier<bool>(false);

  bool get showSettingsOption =>
      !kIsWeb &&
      (Platform.isWindows ||
          Platform.isAndroid ||
          Platform.isMacOS ||
          Platform.isLinux);

  bool get isSupported =>
      !kIsWeb &&
      (Platform.isWindows ||
          Platform.isAndroid ||
          Platform.isMacOS ||
          (Platform.isLinux && _linuxSupported));

  String get linuxBackend => _linuxBackend;

  bool get isLinuxWaylandToplevel =>
      !kIsWeb && Platform.isLinux && _linuxBackend == 'wayland-toplevel';

  String get unavailableHint => Platform.isLinux
      ? '当前桌面环境暂不支持悬浮歌词，请确认已运行在图形会话（X11 或 Wayland）下。'
      : '当前平台暂不支持桌面歌词。';

  Future<bool> requestOverlay() async {
    if (!Platform.isAndroid) return isSupported;
    try {
      return await _channel.invokeMethod<bool>(
            DesktopLyricsChannel.permission,
          ) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  bool _enabled = false;
  DesktopLyricsMode _mode = DesktopLyricsMode.floating;
  bool _locked = false;
  bool _showTranslation = true;
  String _font = 'Microsoft YaHei UI';
  int _outline = 0xC80C0E14;
  double _fontSize = 22.0;
  int _taskbarFontPercent = 40;
  bool _taskbarStackedTranslation = false;
  int _widthPercent = 0;
  int _crossSize = 0;
  int _accentArgb = 0xFF1ED760;
  int _playedStartArgb = 0xFF50FF92;
  int _playedEndArgb = 0xFF73FFB5;
  int _unplayedStartArgb = kDefaultLyricUnplayedArgb;
  int _unplayedEndArgb = kDefaultLyricUnplayedArgb;
  bool _gradientVertical = false;
  bool _customLyricColors = false;

  String _currentSongId = '';
  String _fallbackTitle = appDisplayName;
  List<LyricLine> _lyrics = const [];
  String _lastSentText = '';
  String _lastSentTrans = '';
  double _lastSentProgress = -1;
  DateTime _lastPushTime = DateTime.fromMillisecondsSinceEpoch(0);

  void Function(String action)? onOverlayAction;

  StreamSubscription<MediaItem?>? _mediaSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlaybackState>? _stateSub;
  bool _started = false;

  Future<void> start() async {
    if (_started) return;
    if (!kIsWeb && Platform.isLinux) {
      try {
        final caps = await _channel.invokeMethod<Map>(
          DesktopLyricsChannel.capabilities,
        );
        _linuxSupported = caps?['supported'] == true;
        _linuxBackend = (caps?['backend'] ?? 'none').toString();
      } on PlatformException {
        _linuxSupported = false;
        _linuxBackend = 'none';
      } on MissingPluginException {
        _linuxSupported = false;
        _linuxBackend = 'none';
      }
      supportChanged.value = _linuxSupported;
    }
    if (!isSupported) return;
    _started = true;
    if (Platform.isAndroid || Platform.isMacOS) {
      await lyricLook.load();
      lyricLook.addListener(_refreshLook);
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == DesktopLyricsChannel.onAction &&
          call.arguments is String) {
        final action = call.arguments as String;
        if (action == DesktopLyricsChannel.actionMoved) {
          await _saveCurrentPosition();
          return;
        }
        final handler = MikazsukiMusicHandler();
        switch (action) {
          case DesktopLyricsChannel.actionPrev:
            await handler.skipToPrevious();
            break;
          case DesktopLyricsChannel.actionToggle:
            await handler.toggle();
            break;
          case DesktopLyricsChannel.actionNext:
            await handler.skipToNext();
            break;
          default:
            onOverlayAction?.call(action);
            break;
        }
      }
    });

    final prefs = await SharedPreferences.getInstance();
    final savedX = prefs.getInt(_kPosX);
    final savedY = prefs.getInt(_kPosY);
    final taskbarX = prefs.getInt(_kTaskbarX);
    final vx = prefs.getInt(_kVerticalX);
    final vy = prefs.getInt(_kVerticalY);
    if ((vx != null && vy != null) ||
        taskbarX != null ||
        (savedX != null && savedY != null)) {
      try {
        await _channel.invokeMethod(DesktopLyricsChannel.setPosition, {
          if (savedX != null && savedY != null) ...{'x': savedX, 'y': savedY},
          if (vx != null && vy != null) ...{'vx': vx, 'vy': vy},
          if (taskbarX != null) 'taskbarX': taskbarX,
        });
      } catch (_) {}
    }

    final handler = MikazsukiMusicHandler();
    _mediaSub = handler.mediaItem.listen((item) async {
      await _onMediaChanged(item);
    });
    _posSub = handler.positionStream.listen((pos) {
      _onPositionChanged(pos);
    });
    _stateSub = handler.playbackState
        .distinct((a, b) => a.playing == b.playing)
        .listen((_) {
          if (_enabled) {
            _pushCurrentLine(force: true);
          }
        });
  }

  Future<void> applySettings({
    required bool enabled,
    required DesktopLyricsMode mode,
    required bool locked,
    required bool showTranslation,
    required double fontSize,
    required int taskbarFontPercent,
    bool taskbarStackedTranslation = false,
    required int widthPercent,
    required int crossSize,
    required String font,
    required int outline,
    required Color accentColor,
    ResolvedLyricColors? lyricColors,
  }) async {
    final resolved =
        lyricColors ?? ResolvedLyricColors.fromThemeSeed(accentColor);
    final wasEnabled = _enabled;
    _mode = mode;
    _locked = locked;
    _showTranslation = showTranslation;
    _fontSize = fontSize;
    _taskbarFontPercent = taskbarFontPercent;
    _taskbarStackedTranslation = taskbarStackedTranslation;
    _widthPercent = widthPercent;
    _crossSize = crossSize;
    _font = font;
    _outline = outline;
    _accentArgb = accentColor.toARGB32();
    _playedStartArgb = resolved.playedStart;
    _playedEndArgb = resolved.playedEnd;
    _unplayedStartArgb = resolved.unplayedStart;
    _unplayedEndArgb = resolved.unplayedEnd;
    _gradientVertical = resolved.gradientVertical;
    _customLyricColors = !resolved.isFollowTheme;
    if (!isSupported) return;
    _enabled = enabled;

    try {
      if (_enabled) {
        if (!wasEnabled) {
          await _channel.invokeMethod(DesktopLyricsChannel.show);
          if (!Platform.isWindows) {
            unawaited(_onMediaChanged(MikazsukiMusicHandler().mediaItem.value));
          }
        }
        await _pushCurrentLine(force: true);
      } else if (wasEnabled) {
        await _saveCurrentPosition();
        if (!_enabled) {
          await _channel.invokeMethod(DesktopLyricsChannel.hide);
        }
      }
    } catch (e) {
      debugPrint('DesktopLyricsService error: $e');
    }
  }

  Future<void> flushPosition() async {
    if ((Platform.isWindows || Platform.isLinux) && _enabled) {
      await _saveCurrentPosition();
    }
  }

  Future<void> _saveCurrentPosition() async {
    try {
      final pos = await _channel.invokeMethod<Map>(
        DesktopLyricsChannel.getPosition,
      );
      if (pos == null) return;
      final prefs = await SharedPreferences.getInstance();
      await Future.wait([
        if (pos['x'] is int && pos['y'] is int) ...[
          prefs.setInt(_kPosX, pos['x'] as int),
          prefs.setInt(_kPosY, pos['y'] as int),
        ],
        if (pos['vx'] is int && pos['vy'] is int) ...[
          prefs.setInt(_kVerticalX, pos['vx'] as int),
          prefs.setInt(_kVerticalY, pos['vy'] as int),
        ],
        if (pos['taskbarX'] is int)
          prefs.setInt(_kTaskbarX, pos['taskbarX'] as int),
      ]);
    } catch (_) {}
  }

  Future<void> _onMediaChanged(MediaItem? item) async {
    if (!_enabled && !Platform.isWindows) return;
    if (item == null) {
      _currentSongId = '';
      _fallbackTitle = appDisplayName;
      _lyrics = const [];
      await _pushCurrentLine(force: true);
      return;
    }
    if (item.id == _currentSongId) return;
    _currentSongId = item.id;
    _fallbackTitle =
        '${item.title}${(item.artist ?? '').isNotEmpty ? ' - ${item.artist}' : ''}';
    _lyrics = const [];
    await _pushCurrentLine(force: true);

    try {
      final fetched = await NeteaseApiService().songLyric(item.id);
      if (_currentSongId == item.id) {
        _lyrics = fetched;
        await _pushCurrentLine(force: true);
      }
    } catch (_) {}
  }

  void _onPositionChanged(Duration pos) {
    if (!_enabled) return;
    final now = DateTime.now();
    if (now.difference(_lastPushTime).inMilliseconds < 50) return;
    _pushCurrentLine(position: pos);
  }

  Future<void> _pushCurrentLine({
    Duration? position,
    bool force = false,
  }) async {
    if (!_enabled || !isSupported) return;
    final handler = MikazsukiMusicHandler();
    final pos = position ?? handler.currentPosition;
    final isPlaying = handler.playbackState.value.playing;
    String mainText = _fallbackTitle;
    String transText = '';
    double lineProgress = 0.0;

    if (_lyrics.isNotEmpty) {
      int activeIdx = 0;
      for (int i = _lyrics.length - 1; i >= 0; i--) {
        if (pos >= _lyrics[i].timestamp) {
          activeIdx = i;
          break;
        }
      }
      final cur = _lyrics[activeIdx];
      mainText = cur.text;
      if (_showTranslation && (cur.translation?.trim().isNotEmpty ?? false)) {
        transText = cur.translation!.trim();
      }
      final nextTimestamp = (activeIdx + 1 < _lyrics.length)
          ? _lyrics[activeIdx + 1].timestamp
          : null;
      lineProgress = computeDesktopLyricProgress(
        cur,
        pos,
        nextTimestamp: nextTimestamp,
        songDuration: handler.currentDuration,
      );
    }

    const minProgressDelta = 0.01;
    if (!force &&
        mainText == _lastSentText &&
        transText == _lastSentTrans &&
        (lineProgress - _lastSentProgress).abs() < minProgressDelta) {
      return;
    }

    _lastSentText = mainText;
    _lastSentTrans = transText;
    _lastSentProgress = lineProgress;
    _lastPushTime = DateTime.now();

    try {
      await _channel.invokeMethod(
        DesktopLyricsChannel.update,
        buildUpdatePayload(
          mainText: mainText,
          transText: transText,
          isPlaying: isPlaying,
          lineProgress: lineProgress,
        ),
      );
    } catch (_) {}
  }

  @visibleForTesting
  Map<String, dynamic> buildUpdatePayload({
    required String mainText,
    required String transText,
    required bool isPlaying,
    required double lineProgress,
  }) => {
    'text': _mode == DesktopLyricsMode.vertical ? column(mainText) : mainText,
    'translation': _mode == DesktopLyricsMode.vertical
        ? column(transText)
        : transText,
    'mode': _mode.id,
    'showTranslation': _showTranslation,
    'locked': _locked,
    'playing': isPlaying,
    'progress': lineProgress,
    'fontSize': _fontSize,
    'taskbarFontPercent': _taskbarFontPercent,
    'taskbarStackedTranslation': _taskbarStackedTranslation,
    'widthPercent': _widthPercent,
    'crossSize': _crossSize,
    'font': _font,
    'outline': _outline,
    'accentColor': _accentArgb,
    'playedStart': _playedStartArgb,
    'playedEnd': _playedEndArgb,
    'unplayedStart': _unplayedStartArgb,
    'unplayedEnd': _unplayedEndArgb,
    'gradientVertical': _gradientVertical,
    'customLyricColors': _customLyricColors,
    if (Platform.isAndroid || Platform.isMacOS)
      ...lyricLook.values(_mode.id, menu: Platform.isMacOS),
  };

  void _refreshLook() => unawaited(_pushCurrentLine(force: true));

  Future<void> resetPosition() async {
    if (kIsWeb ||
        !(Platform.isAndroid || Platform.isMacOS || Platform.isLinux)) {
      return;
    }
    try {
      await _channel.invokeMethod<void>(DesktopLyricsChannel.resetPosition);
    } on PlatformException {
      // Ignore on platform runners that do not support position reset.
    } on MissingPluginException {
      // Ignore in tests or headless runners.
    }
  }

  Future<void> dispose() async {
    lyricLook.removeListener(_refreshLook);
    _channel.setMethodCallHandler(null);
    await _saveCurrentPosition();
    await _mediaSub?.cancel();
    await _posSub?.cancel();
    await _stateSub?.cancel();
  }
}
