import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/audio_fader.dart';

void main() {
  late List<double> levels;
  late AudioFader fader;
  setUp(() {
    levels = [];
    fader = AudioFader((v) async {
      levels.add(v);
    });
  });
  test(
    'fade starts silent, reaches selected level and falls to zero',
    () async {
      await fader.setVolume(65);
      expect(levels.single, 0);
      await fader.fade(true, duration: const Duration(milliseconds: 100));
      expect(levels.last, 65);
      expect(levels, orderedEquals([...levels]..sort()));
      expect(levels.any((v) => v > 0 && v < 65), isTrue);
      levels.clear();
      expect(
        await fader.fade(false, duration: const Duration(milliseconds: 90)),
        isTrue,
      );
      expect(levels.last, 0);
      expect(levels.reversed, orderedEquals([...levels]..sort()));
    },
  );
  test('resume cancels an unfinished pause without resetting volume', () async {
    await fader.fade(true, duration: Duration.zero);
    final pause = fader.fade(false);
    await Future<void>.delayed(const Duration(milliseconds: 36));
    final resume = fader.fade(true);
    expect(await pause, isFalse);
    expect(await resume, isTrue);
    expect(levels.last, 80);
    expect(levels, isNot(contains(0.0)));
  });
  test('volume, ducking and mute survive transitions', () async {
    final playback = fader.fade(
      true,
      duration: const Duration(milliseconds: 100),
    );
    await fader.setVolume(40);
    await fader.duck(true);
    await playback;
    expect(levels.last, 12);
    await fader.duck(false);
    expect(levels.last, 40);
    await fader.setVolume(0);
    levels.clear();
    await fader.fade(false);
    await fader.fade(true);
    expect(levels, everyElement(0));
  });
  test(
    'disabled fades jump to the target without intermediate levels',
    () async {
      fader.enabled = false;
      await fader.fade(true);
      await fader.fade(false);
      expect(levels, [80, 0]);
      fader.enabled = true;
      final pending = fader.fade(true);
      fader.enabled = false;
      expect(await pending, isTrue);
      expect(levels.last, 80);
    },
  );

  test('slow device writes cannot override the final user choice', () async {
    final slow = AudioFader((v) async {
      await Future<void>.delayed(const Duration(milliseconds: 15));
      levels.add(v);
    });
    final play = slow.fade(true);
    await slow.setVolume(0);
    slow.cancel();
    await play;
    expect(levels.last, 0);
  });

  test('exposes gain, fadingIn state, and explicit sync for self-heal', () async {
    expect(fader.gain, 0);
    expect(fader.isFadingIn, isFalse);

    final ramp = fader.fade(true, duration: const Duration(milliseconds: 80));
    expect(fader.isFadingIn, isTrue);
    expect(await ramp, isTrue);
    expect(fader.isFadingIn, isFalse);
    expect(fader.gain, 1.0);

    levels.clear();
    await fader.sync();
    expect(levels, [80.0]);

    final down = fader.fade(false, duration: const Duration(milliseconds: 80));
    expect(fader.isFadingIn, isFalse);
    fader.cancel();
    expect(await down, isFalse);
    expect(fader.isFadingIn, isFalse);
  });

  test('MuteMemory restores the exact pre-mute volume instead of jumping to max', () {
    final memory = MuteMemory();

    expect(memory.setVolume(27.5), 27.5);
    expect(memory.isMuted, isFalse);

    expect(memory.toggleMute(), 0.0);
    expect(memory.isMuted, isTrue);
    expect(memory.volumeBeforeMute, 27.5);

    expect(memory.toggleMute(), 27.5);
    expect(memory.isMuted, isFalse);

    // Even a very quiet intentional volume (< 1%) is preserved on explicit mute.
    expect(memory.setVolume(0.6), 0.6);
    expect(memory.toggleMute(), 0.0);
    expect(memory.toggleMute(), 0.6);

    // Dragging slider down to 0 and clicking unmute restores last audible level.
    memory.setVolume(38.0);
    memory.setVolume(0.0);
    expect(memory.isMuted, isTrue);
    expect(memory.toggleMute(), 38.0);

    // Restores persisted pre-mute level after app restart while muted.
    final restarted = MuteMemory();
    restarted.restoreFromPrefs(savedVolume: 0.0, savedBeforeMute: 42.0);
    expect(restarted.isMuted, isTrue);
    expect(restarted.toggleMute(), 42.0);

    // Safe moderate fallback (50%) if booted muted with no stored history.
    final freshMuted = MuteMemory();
    freshMuted.restoreFromPrefs(savedVolume: 0.0, savedBeforeMute: null);
    expect(freshMuted.toggleMute(), 50.0);
  });
}
