import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/update_mirror_speed.dart';

void main() {
  test('speed probe accepts only a complete matching byte range', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final res = request.response;
      expect(request.headers.value('range'), 'bytes=0-131071');
      if (request.uri.path != '/html') {
        res.statusCode = 206;
        res.headers.set('content-range', 'bytes 0-131071/200000');
        res.add(List.filled(request.uri.path == '/short' ? 10 : 131072, 0));
      }
      await res.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    expect(await measureMirror('$base/ok', 200000), greaterThan(0));
    expect(await measureMirror('$base/short', 200000), 0);
    expect(await measureMirror('$base/html', 200000), 0);
  });
}
