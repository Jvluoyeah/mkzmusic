import 'dart:async';
import 'dart:io';

/// Effective transfer rate including connection setup and redirects.
Future<double> measureMirror(String url, int size) async {
  if (size <= 0) return 0;
  final bytes = size.clamp(1, 128 * 1024);
  final client = HttpClient()..autoUncompress = false;
  final clock = Stopwatch()..start();
  Future<double> sample() async {
    final request = await client.getUrl(Uri.parse(url));
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-${bytes - 1}');
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    final response = await request.close();
    if (response.statusCode != HttpStatus.partialContent ||
        response.headers.value(HttpHeaders.contentRangeHeader) !=
            'bytes 0-${bytes - 1}/$size') {
      return 0;
    }
    var received = 0;
    await for (final chunk in response) {
      received += chunk.length;
      if (received > bytes) return 0;
    }
    return received == bytes
        ? bytes *
              Duration.microsecondsPerSecond /
              (clock.elapsedMicroseconds + 1)
        : 0;
  }

  try {
    return await sample().timeout(const Duration(seconds: 5));
  } catch (_) {
    return 0;
  } finally {
    client.close(force: true);
  }
}

class UpdateMirrorSpeed {
  UpdateMirrorSpeed({this.measure = measureMirror});
  final Future<double> Function(String, int) measure;
  final _age = Stopwatch();
  String? _key;
  Future<Map<String, double>>? _last;
  bool _running = false;

  // Share a manual test with an immediately following automatic download.
  Future<Map<String, double>> test(
    List<String> mirrors,
    int size, {
    bool refresh = false,
  }) {
    final key = '$size|${mirrors.join('|')}';
    if (_key == key &&
        (_running || (!refresh && _age.elapsed < const Duration(minutes: 2)))) {
      return _last!;
    }
    _key = key;
    _running = true;
    _age
      ..reset()
      ..start();
    return _last = Future.wait(mirrors.map((url) => measure(url, size)))
        .then((rates) => Map.fromIterables(mirrors, rates))
        .whenComplete(() {
          if (_key == key) _running = false;
        });
  }

  static List<String> ranked(Map<String, double> rates) {
    final result = <String>[];
    for (final entry in rates.entries) {
      final slower = result.indexWhere((url) => rates[url]! < entry.value);
      result.insert(slower < 0 ? result.length : slower, entry.key);
    }
    return result;
  }
}
