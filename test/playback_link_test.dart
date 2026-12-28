import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late HttpServer server;
  late NeteaseApiService api;
  final requests = <String>[];
  late Object Function(Uri) respond;
  int v1Status = 200;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    v1Status = 200;
    requests.clear();
    server.listen((request) async {
      requests.add(request.uri.path);
      final result = respond(request.uri);
      if (request.uri.path.endsWith('/v1')) {
        request.response.statusCode = v1Status;
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(result));
      await request.response.close();
    });
    SharedPreferences.setMockInitialValues({
      'api_enhanced_use_external': true,
      'api_enhanced_base_url': 'http://127.0.0.1:${server.port}',
    });
    api = NeteaseApiService();
    await api.init();
    api.invalidatePlayInfo('42');
  });
  tearDown(() => server.close(force: true));

  test('numeric strings do not discard a working link', () async {
    respond = (_) => {
      'code': 200,
      'data': [
        {
          'id': 42,
          'url': 'http://example.org/a',
          'br': '320000',
          'size': '888',
        },
      ],
    };
    final info = await api.songPlayInfo('42');
    expect(info.url, 'https://example.org/a');
    expect(info.br, 320000);
    expect(info.size, 888);
    expect(requests, hasLength(1));
  });

  test('ignores invalid links and tries the legacy cloud endpoint', () async {
    respond = (uri) => {
      'data': [
        {'url': uri.path.endsWith('v1') ? 'null' : 'https://example.org/b'},
      ],
    };
    expect((await api.songPlayInfo('42')).url, 'https://example.org/b');
    expect(requests, ['/song/url/v1', '/song/url/v1', '/song/url']);
  });

  test('login rejection is not cached or retried as another quality', () async {
    respond = (_) => {'code': 301};
    expect((await api.songPlayInfo('42')).failure, PlayLinkFailure.login);
    expect(requests, hasLength(1));
    respond = (_) => {
      'data': [
        {'url': 'https://example.org/fresh'},
      ],
    };
    expect((await api.songPlayInfo('42')).url, 'https://example.org/fresh');
  });

  test('a missing v1 endpoint falls back to the same server', () async {
    v1Status = 404;
    respond = (_) => {
      'data': [
        {'url': 'https://example.org/legacy'},
      ],
    };
    expect((await api.songPlayInfo('42')).url, 'https://example.org/legacy');
    expect(requests, ['/song/url/v1', '/song/url']);
  });

  test('a transient failure retries once on the selected server', () async {
    respond = (_) {
      v1Status = requests.length == 1 ? 503 : 200;
      return {
        'data': [
          {'url': 'https://example.org/retry'},
        ],
      };
    };
    expect((await api.songPlayInfo('42')).url, 'https://example.org/retry');
    expect(requests, ['/song/url/v1', '/song/url/v1']);
  });

  test('a rejected track cannot supply a usable link', () async {
    respond = (_) => {
      'data': [
        {'code': 403, 'url': 'https://example.org/no'},
      ],
    };
    final info = await api.songPlayInfo('42');
    expect(info.url, isEmpty);
    expect(requests, hasLength(1));
  });

  test('a service rejection stops retries even with HTTP success', () async {
    respond = (_) => {'code': -460};
    expect((await api.songPlayInfo('42')).failure, PlayLinkFailure.service);
    expect(requests, hasLength(1));
  });

  test('request timeouts stop after one retry', () async {
    v1Status = 408;
    respond = (_) => {};
    expect((await api.songPlayInfo('42')).failure, PlayLinkFailure.network);
    expect(requests, ['/song/url/v1', '/song/url/v1']);
  });

  test('a session change prevents quality fallback and caching', () async {
    respond = (_) => {'data': []};
    final pending = api.songPlayInfo('42');
    await api.setCookie('');
    expect((await pending).failure, PlayLinkFailure.sessionChanged);
    expect(requests, hasLength(1));
  });

  test('discard an in-flight result after switching servers', () async {
    respond = (_) => {
      'data': [
        {'url': 'https://example.org/old'},
      ],
    };
    final pending = api.songPlayInfo('42');
    await api.setBaseUrl('http://localhost:${server.port}');
    expect((await pending).failure, PlayLinkFailure.sessionChanged);
    await api.setBaseUrl('http://127.0.0.1:${server.port}');
    respond = (_) => {
      'data': [
        {'url': 'https://example.org/new'},
      ],
    };
    expect((await api.songPlayInfo('42')).url, 'https://example.org/new');
  });
}
