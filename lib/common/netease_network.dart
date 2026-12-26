/// Shared NetEase networking constants and helpers kept in `lib/common/` so
/// core services never depend on UI widgets.
library;

/// Host suffixes that must bypass local HTTP proxies to keep NetEase audio and
/// metadata requests fast and reliable under system proxy tools (e.g. Clash).
/// Keep in sync with `android/.../DirectNetworkController.kt` and
/// `windows/runner/main.cpp`.
const List<String> kNeteaseDirectSuffixes = [
  '163.com',
  '126.net',
  '127.net',
  'netease.com',
  '163yun.com',
  '126.com',
  '163.cn',
  '163jiasu.com',
  '166cdn.com',
  'ydstatic.com',
];

bool isDirectNeteaseHost(String host) {
  final normalized = host.trim().toLowerCase();
  if (normalized.isEmpty) return false;
  for (final suffix in kNeteaseDirectSuffixes) {
    if (normalized == suffix || normalized.endsWith('.$suffix')) {
      return true;
    }
  }
  return false;
}

/// Hosts that benefit from system VPN / proxy routing (e.g. GitHub Releases
/// fallback when mainland update mirrors fail).
bool isSystemProxyPreferredHost(String host) {
  final normalized = host.trim().toLowerCase();
  if (normalized.isEmpty) return false;
  const suffixes = ['github.com', 'githubusercontent.com'];
  for (final suffix in suffixes) {
    if (normalized == suffix || normalized.endsWith('.$suffix')) {
      return true;
    }
  }
  return false;
}

/// Required headers when fetching `music.126.net` / `126.net` artwork and audio.
const Map<String, String> kNeteaseMediaHeaders = {
  'User-Agent':
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
  'Referer': 'https://music.163.com/',
};

/// Normalizes NetEase artwork URLs to HTTPS and appends optional size query.
String normalizeMusicImageUrl(String imageUrl, {int? pWidth, int? pHeight}) {
  var url = imageUrl.trim();
  if (url.isEmpty || url == 'null') return '';
  if (url.startsWith('file://')) return url;
  if (url.startsWith('http://')) {
    url = 'https://${url.substring(7)}';
  }
  if (pWidth != null && pHeight != null && !url.contains('param=')) {
    final sep = url.contains('?') ? '&' : '?';
    url = '$url${sep}param=${pWidth}y$pHeight';
  }
  return url;
}
