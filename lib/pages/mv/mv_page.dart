import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../common/mikazsuki_music_handler.dart';
import '../../common/playback_health.dart';
import '../../widgets/cache_image.dart';
import 'provider.dart';
import '../../common/netease_api_service.dart';

class MvPage extends ConsumerStatefulWidget {
  final int id;
  const MvPage(this.id, {super.key});
  @override
  ConsumerState<MvPage> createState() => _MvPageState();
}

class _MvPageState extends ConsumerState<MvPage> {
  final player = Player(
    configuration: const PlayerConfiguration(
      title: 'Lunote MV',
      logLevel: MPVLogLevel.warn,
    ),
  );
  late final controller = VideoController(player);
  late final StreamSubscription<String> errors;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    errors = player.stream.error.listen((_) => fail());
    start();
  }

  void fail() {
    if (mounted) setState(() => failed = true);
  }

  Future<void> _configureAudio() async {
    final platform = player.platform;
    if (platform is! NativePlayer) return;
    try {
      await platform.setProperty('mute', 'no');
      await platform.setProperty('audio-exclusive', 'no');
      if (!kIsWeb && Platform.isMacOS) {
        final props = macOsMpvAudioProperties(stage: 0);
        for (final entry in props.entries) {
          await platform.setProperty(entry.key, entry.value);
        }
      }
    } catch (_) {}
  }

  Future<void> start() async {
    try {
      final data = await ref.read(mvUrlProvider(widget.id).future);
      if (!mounted) return;
      await MikazsukiMusicHandler().pause();
      await _configureAudio();
      if (mounted) {
        await player.open(Media(data.url, httpHeaders: kNeteaseMediaHeaders));
      }
    } catch (_) {
      fail();
    }
  }

  @override
  void dispose() {
    errors.cancel();
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = ref.watch(mvUrlProvider(widget.id));
    return Scaffold(
      appBar: AppBar(title: const Text('MV')),
      body: Center(
        child: failed
            ? TextButton.icon(
                onPressed: () {
                  setState(() => failed = false);
                  ref.invalidate(mvUrlProvider(widget.id));
                  start();
                },
                icon: const Icon(Icons.refresh_rounded),
                label: Text(
                  video.error is CatalogVerificationRequired
                      ? '网易云需要验证，请登录后重试'
                      : '视频暂时无法播放，点击重试',
                ),
              )
            : video.isLoading
            ? const CircularProgressIndicator()
            : Video(controller: controller),
      ),
    );
  }
}
