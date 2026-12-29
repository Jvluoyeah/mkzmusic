import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/linux_mpris.dart';
import 'package:mikazsukis_playlist/common/mikazsuki_music_handler.dart';
import 'package:mikazsukis_playlist/common/playback_session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MikazsukiMusicHandler player;
  late LinuxMpris session;
  const song = MediaItem(
    id: '1',
    title: 'Track',
    duration: Duration(seconds: 30),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    player = MikazsukiMusicHandler.withoutAudio(PlaybackSessionStore());
    player.queue.add([song]);
    player.mediaItem.add(song);
    await player.seek(const Duration(seconds: 10));
    session = LinuxMpris(player);
  });

  tearDown(() async {
    await session.dispose();
    await player.dispose();
  });

  test(
    'relative seek uses live position, respects boundaries and next',
    () async {
      await session.doSeek(5500000);
      expect(player.currentPosition, const Duration(milliseconds: 15500));
      await session.doSeek(-2000000);
      expect(session.getPosition().value, 13500000);
      await session.doSeek(-20000000);
      expect(player.currentPosition, Duration.zero);
      var skipped = false;
      player.roomNext = () async {
        skipped = true;
      };
      await session.doSeek(31000000);
      expect(skipped, isTrue);
    },
  );

  test(
    'volume uses the player scale in both directions and preserves mute memory',
    () async {
      expect(session.getVolume().value, 0.8);
      await session.setVolume(0.25);
      expect(player.currentVolume, 25);
      await session.setVolume(0);
      expect(player.isMuted, isTrue);
      await player.toggleMute();
      expect(session.getVolume().value, 0.25);
      await player.setVolume(48);
      expect(session.getVolume().value, 0.48);
      await session.setVolume(1.5);
      expect(player.currentVolume, 100);
      expect(
        await session.setVolume(double.nan),
        isA<DBusMethodErrorResponse>(),
      );
      expect(player.currentVolume, 100);
    },
  );

  test('session bus forwards seek, metadata and volume', () async {
    await session.start();
    final client = DBusClient.session();
    addTearDown(client.close);
    final remote = DBusRemoteObject(
      client,
      name: session.busName,
      path: session.path,
    );
    const iface = 'org.mpris.MediaPlayer2.Player';
    final seeked = DBusRemoteObjectSignalStream(
      object: remote,
      interface: iface,
      name: 'Seeked',
    ).first.timeout(const Duration(seconds: 5));
    final volumeChanged = remote.propertiesChanged
        .firstWhere(
          (event) => event.changedProperties['Volume'] == const DBusDouble(0.6),
        )
        .timeout(const Duration(seconds: 5));
    // Round trip after subscribing so the bus has installed the signal matches.
    expect(await client.nameHasOwner(session.busName), isTrue);
    await remote.callMethod(iface, 'Seek', [const DBusInt64(5000000)]);
    expect(player.currentPosition.inSeconds, 15);
    expect((await seeked).values.single, const DBusInt64(15000000));
    final metadata = (await remote.getProperty(
      iface,
      'Metadata',
    )).asStringVariantDict();
    expect(metadata['xesam:title'], const DBusString('Track'));
    await remote.callMethod(iface, 'SetPosition', [
      metadata['mpris:trackid']!,
      const DBusInt64(3000000),
    ]);
    expect(player.currentPosition.inSeconds, 3);
    player.mediaItem.add(const MediaItem(id: '2', title: 'Next'));
    await remote.callMethod(iface, 'SetPosition', [
      metadata['mpris:trackid']!,
      const DBusInt64(9000000),
    ]);
    expect(player.currentPosition.inSeconds, 3);
    await remote.setProperty(iface, 'Volume', const DBusDouble(0.25));
    expect(player.currentVolume, 25);
    await player.setVolume(60);
    expect((await volumeChanged).propertiesInterface, iface);
    expect(await remote.getProperty(iface, 'Volume'), const DBusDouble(0.6));
  }, skip: !Platform.isLinux || !const bool.fromEnvironment('TEST_MPRIS_BUS'));
}
