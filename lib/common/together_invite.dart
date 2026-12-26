import 'dart:io';

class TogetherInvite {
  final String roomId, inviter, songId;
  final bool multi;
  const TogetherInvite(
    this.roomId,
    this.inviter, {
    this.songId = '',
    this.multi = false,
  });

  Uri get url => Uri.https(
    'st.music.163.com',
    multi
        ? '/listen-together/multishare/index.html'
        : '/listen-together/share/index.html',
    {
      if (multi) 'isFLT': 'false',
      if (!multi && songId.isNotEmpty) 'songId': songId,
      'roomId': roomId,
      multi ? 'inviterUid' : 'inviterId': inviter,
    },
  );

  static final _url = RegExp(r'https?://[^\s<>"，。！）】)]+', caseSensitive: false);
  static Future<TogetherInvite?> parse(
    String input, {
    Future<Uri?> Function(Uri)? redirect,
  }) async {
    final text = input
        .replaceAll(r'\:', ':')
        .replaceAll(r'\/', '/')
        .replaceAll('&amp;', '&');
    final match = _url.firstMatch(text);
    if (match == null) return null;
    var uri = Uri.tryParse(match[0]!);
    for (var i = 0; i < 4 && uri != null; i++) {
      if (uri.userInfo.isNotEmpty ||
          uri.hasPort ||
          !['https', 'http'].contains(uri.scheme)) {
        return null;
      }
      if (uri.host == '163cn.tv' ||
          uri.host == '163cn.link' ||
          uri.host == 'y.music.163.com' ||
          uri.host == 'music.163.com' && uri.path.startsWith('/m/')) {
        if (i == 3) return null;
        uri = await (redirect ?? _expand)(uri.replace(scheme: 'https'));
        continue;
      }
      if (!['st.music.163.com', 'music.163.com'].contains(uri.host)) {
        return null;
      }
      final p = uri.queryParameters;
      final room = p['roomId'] ?? '';
      final uid = p['inviterUid'] ?? p['inviterId'] ?? '';
      final song = p['songId'] ?? '';
      if (!RegExp(r'^[\w-]{1,128}$').hasMatch(room) ||
          !RegExp(r'^[1-9]\d{0,23}$').hasMatch(uid)) {
        return null;
      }
      return TogetherInvite(
        room,
        uid,
        songId: RegExp(r'^[1-9]\d{0,23}$').hasMatch(song) ? song : '',
        multi:
            uri.path.contains('/multi/') ||
            uri.path.contains('/multishare/') ||
            p.containsKey('inviterUid'),
      );
    }
    return null;
  }

  static Future<Uri?> _expand(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client.getUrl(uri);
      req.followRedirects = false;
      final res = await req.close().timeout(const Duration(seconds: 7));
      final location = res.headers.value(HttpHeaders.locationHeader);
      return res.isRedirect && location != null ? uri.resolve(location) : null;
    } finally {
      client.close(force: true);
    }
  }
}
