import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/netease_network.dart';
import 'package:mikazsukis_playlist/common/platform_channels.dart';

void main() {
  test('canonical platform channel wire names remain stable', () {
    expect(DesktopLyricsChannel.channel.name, 'mikazsuki/desktop_lyrics');
    expect(TrayChannel.channel.name, 'mikazsuki/tray');
    expect(TrayChannel.setWindowTheme, 'setWindowTheme');
    expect(PlayerKeysChannel.channel.name, 'mikazsuki/player_keys');
    expect(StorageChannel.channel.name, 'lunote/storage');
    expect(SessionLevelChannel.channel.name, 'lunote/session_level');
    expect(UpdaterChannel.channel.name, 'com.mikazsuki.playlist/updater');
    expect(UpdaterChannel.supportedAbis, 'supportedAbis');
    expect(DirectNetworkChannel.channel.name, 'lunote/network');
    expect(AudioOutputChannel.channel.name, 'lunote/audio_output');
    expect(AudioOutputChannel.defaultChanged, 'defaultOutputChanged');
  });

  test('isDirectNeteaseHost matches NetEase domains and excludes others', () {
    for (final host in [
      'music.163.com',
      '163.com',
      'p1.music.126.net',
      'm7.music.126.net',
      'wanproxy.127.net',
      'interface.netease.com',
      'ac.dun.163yun.com',
      'm704.music.126.net.163jiasu.com',
      'm801.music.126.net.166cdn.com',
    ]) {
      expect(isDirectNeteaseHost(host), isTrue, reason: host);
    }
    for (final host in [
      'github.com',
      'api.github.com',
      'music.mikazsuki.top',
      'evil163.com',
      'fake126.net',
    ]) {
      expect(isDirectNeteaseHost(host), isFalse, reason: host);
    }
  });

  test('normalizeMusicImageUrl enforces HTTPS and appends size query', () {
    expect(
      normalizeMusicImageUrl(
        'http://p1.music.126.net/abc.jpg',
        pWidth: 400,
        pHeight: 400,
      ),
      'https://p1.music.126.net/abc.jpg?param=400y400',
    );
    expect(
      normalizeMusicImageUrl(
        'https://p1.music.126.net/abc.jpg?param=200y200',
        pWidth: 400,
        pHeight: 400,
      ),
      'https://p1.music.126.net/abc.jpg?param=200y200',
    );
    expect(
      normalizeMusicImageUrl('file:///tmp/cover.png', pWidth: 400, pHeight: 400),
      'file:///tmp/cover.png',
    );
    expect(normalizeMusicImageUrl('null'), '');
  });
}
