import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('local lyrics accept UTF-8, GBK and both UTF-16 byte orders', () async {
    final dir = await Directory.systemTemp.createTemp('lyrics');
    final file = File('${dir.path}/track.lrc');
    addTearDown(() async {
      await file.delete();
      await dir.delete();
    });
    const line = '[00:01]中文';
    final le = [
      for (final unit in line.codeUnits) ...[unit & 255, unit >> 8],
    ];
    final be = [
      for (final unit in line.codeUnits) ...[unit >> 8, unit & 255],
    ];
    for (final bytes in [
      utf8.encode(line),
      [...ascii.encode('[00:01]'), 0xd6, 0xd0, 0xce, 0xc4],
      [255, 254, ...le],
      [254, 255, ...be],
      le,
      be,
    ]) {
      await file.writeAsBytes(bytes);
      final result = await NeteaseApiService().songLyric(
        dir.uri.resolve('track.mp3').toString(),
      );
      expect(result.single.text, '中文');
    }
  });
  test('NetEase colon fractions align with decimal timestamps', () {
    final lines = NeteaseApiService.parseLrc(
      '{"t":0,"c":[{"tx":"credit"}]}\n[00:13:93]A\n[00:15:37]B',
      tlyric: '[by:sample]\n[00:13.930]甲\n[00:15:37]乙',
    );
    expect(lines.map((l) => l.timestamp.inMilliseconds), [13930, 15370]);
    expect(lines.map((l) => l.text), ['A', 'B']);
    expect(lines.map((l) => l.translation), ['甲', '乙']);
  });

  test('mixed precision, repeated timestamps and punctuation in text', () {
    final lines = NeteaseApiService.parseLrc(
      '[01:02:005][00:01.5]A: B, C\r[00:09]D\r\n[00：02，06]E\n[00:03,456]F',
    );
    expect(lines.map((l) => l.timestamp.inMilliseconds), [
      1500,
      2060,
      3456,
      9000,
      62005,
    ]);
    expect(lines.first.text, 'A: B, C');
    expect(lines.last.text, lines.first.text);
    expect(NeteaseApiService.parseLrc('[by:test]\n[00:00:00] '), isEmpty);
  });

  test('public track 2148656051 has timed original and translation', () async {
    SharedPreferences.setMockInitialValues({});
    final api = NeteaseApiService();
    await api.init();
    final lines = await api.songLyric('2148656051');
    final translated = lines.where(
      (line) => line.translation?.isNotEmpty == true,
    );
    print('Parsed ${lines.length} lines, ${translated.length} translated');
    expect(lines.length, greaterThan(20));
    expect(translated.length, greaterThan(20));
    expect(translated.first.timestamp.inMilliseconds, 13930);
  }, skip: !const bool.fromEnvironment('LIVE_CATALOG'));
}
