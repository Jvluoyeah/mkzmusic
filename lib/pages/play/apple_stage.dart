part of 'desktop_play_page.dart';

class _AppleStage extends ConsumerWidget {
  const _AppleStage({
    required this.full,
    required this.media,
    required this.playing,
    required this.playback,
    required this.handler,
    required this.lyrics,
    required this.options,
  });
  final bool full, playing;
  final MediaItem? media;
  final PlaybackState? playback;
  final MikazsukiMusicHandler handler;
  final AsyncValue<List<LyricLine>> lyrics;
  final AppleOptions options;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    final accent =
        (appearance.followCoverColor
            ? ref.watch(dynamicColorProvider).value?.primary
            : null) ??
        Theme.of(context).colorScheme.primary;
    final style = ref.read(appearanceProvider.notifier);
    final controls = ref.read(appleOptionsProvider.notifier);
    final view = options[AppleOption.view];
    final art = media?.artUri?.toString() ?? '';
    final width = MediaQuery.sizeOf(context).width;
    return Theme(
      data: buildAppleNowPlayingTheme(accent),
      child: Builder(
        builder: (context) => Material(
          color: const Color(0xff15171c),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AppleFluidBackdrop(
              artUrl: art,
              accentColor: accent,
              isPlaying: playing,
              options: options,
            ),
            SafeArea(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: width * .032,
                  vertical: 8,
                ),
                child: Column(
                  children: [
                    WindowHeader(
                      enabled: !full,
                      child: Row(
                      children: [
                        IconButton(
                          tooltip: full ? '退出全屏 (Esc)' : '返回',
                          icon: Icon(
                            full
                                ? Icons.fullscreen_exit_rounded
                                : Icons.keyboard_arrow_down_rounded,
                          ),
                          onPressed: () {
                            if (full) {
                              playerKeys.onAction?.call(PlayerAction.screen);
                            } else if (context.canPop()) {
                              context.pop();
                            }
                          },
                        ),
                        IconButton(
                          tooltip: '关闭 Apple Music 沉浸效果',
                          onPressed: () => style.setAppleNowPlaying(false),
                          icon: const Icon(Icons.auto_awesome_rounded),
                        ),
                        if (!full) const SizedBox(width: 48),
                        const Spacer(),
                        IconButton(
                          tooltip: '歌词动效',
                          onPressed: () => showEffects(context),
                          icon: const Icon(Icons.motion_photos_on_outlined),
                        ),
                        IconButton(
                          tooltip: '沉浸设置',
                          onPressed: () => _appleSettings(context),
                          icon: const Icon(Icons.settings_outlined),
                        ),
                        if (!full)
                          IconButton(
                            tooltip: '全屏播放器',
                            onPressed: () =>
                                playerKeys.onAction?.call(PlayerAction.screen),
                            icon: const Icon(Icons.fullscreen_rounded),
                          ),
                        if (!full && Platform.isWindows) const WindowButtons(),
                      ],
                    )),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: width * .032),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (view != 2)
                              Expanded(
                                flex: 4,
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: view == 1 ? 620 : 510,
                                    ),
                                    child: LayoutBuilder(
                                      builder: (context, box) =>
                                          _controls(context, ref, box, accent),
                                    ),
                                  ),
                                ),
                              ),
                            if (view == 0)
                              SizedBox(
                                width: math.max(12.0, width * .075 - 28.0),
                              ),
                            if (view != 1)
                              Expanded(
                                flex: 5,
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 1024,
                                    ),
                                    child: _AutoScrollLyricsPanel(
                                      immersive: true,
                                      appleStyle: true,
                                      lyricsAsync: lyrics,
                                      handler: handler,
                                      showTranslation:
                                          appearance.showLyricTranslation,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        if (view == 2)
                          SizedBox(width: 260, child: _transport(context)),
                        if (view == 2 &&
                            media != null &&
                            !media!.id.startsWith('file:'))
                          _toggle(
                            '歌曲评论',
                            Icons.forum_outlined,
                            false,
                            () => showSongCommentsSheet(
                              context,
                              songId: media!.id,
                              songTitle: media!.title,
                            ),
                          ),
                        const Spacer(),
                        if (view != 1) ...[
                          _toggle(
                            '歌词翻译',
                            Icons.translate_rounded,
                            appearance.showLyricTranslation,
                            () => style.setShowLyricTranslation(
                              !appearance.showLyricTranslation,
                            ),
                          ),
                          _toggle(
                            '逐字高亮',
                            Icons.graphic_eq_rounded,
                            options.enabled(AppleOption.karaoke),
                            () => controls.set(
                              AppleOption.karaoke,
                              1 - options[AppleOption.karaoke],
                            ),
                          ),
                          _toggle(
                            '罗马音',
                            Icons.abc_rounded,
                            options.enabled(AppleOption.roman),
                            () => controls.set(
                              AppleOption.roman,
                              1 - options[AppleOption.roman],
                            ),
                          ),
                        ],
                        _toggle(
                          '仅歌词',
                          Icons.lyrics_outlined,
                          view == 2,
                          () =>
                              controls.set(AppleOption.view, view == 2 ? 0 : 2),
                        ),
                        _toggle(
                          '仅封面',
                          Icons.album_outlined,
                          view == 1,
                          () =>
                              controls.set(AppleOption.view, view == 1 ? 0 : 1),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _controls(
    BuildContext context,
    WidgetRef ref,
    BoxConstraints box,
    Color accent,
  ) {
    final volume = box.maxHeight >= 420;
    final size = (box.maxHeight - (volume ? 265 : 205)).clamp(
      0.0,
      box.maxWidth,
    );
    return Center(
      child: SizedBox(
        width: math.max(size, math.min(280.0, box.maxWidth)),
        child: SingleChildScrollView(
          primary: false,
          clipBehavior: Clip.none,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (size > 48) ...[
                _cover(context, size, accent),
                const SizedBox(height: 20),
              ],
              _metadata(context, ref),
              _seek(),
              const SizedBox(height: 8),
              _transport(context),
              if (volume)
                StreamBuilder<double>(
                  stream: handler.volumeStream,
                  initialData: handler.currentVolume,
                  builder: (_, v) {
                    final vol = (v.data ?? 0).clamp(0.0, 100.0);
                    return Row(
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          tooltip: vol == 0 ? '取消静音' : '静音',
                          onPressed: () => handler.toggleMute(),
                          icon: Icon(
                            vol == 0
                                ? Icons.volume_off_rounded
                                : Icons.volume_down_rounded,
                            size: 17,
                            color: Colors.white70,
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: vol,
                            max: 100,
                            onChanged: handler.setVolume,
                          ),
                        ),
                        const Icon(
                          Icons.volume_up_rounded,
                          size: 17,
                          color: Colors.white70,
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cover(BuildContext context, double size, Color accent) {
    final art = media?.artUri?.toString() ?? '';
    final reduced = MediaQuery.disableAnimationsOf(context);
    return ListenableBuilder(
      listenable: playerKeys,
      builder: (_, _) => AnimatedScale(
        scale: playing || reduced ? 1 : .89,
        duration: reduced ? Duration.zero : const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
        child: AnimatedSwitcher(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 420),
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.center,
            children: [if (previous.isNotEmpty) previous.last, ?current],
          ),
          child: Container(
            key: ValueKey(art),
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(size * .045),
              boxShadow: playerKeys.lights.contains(PlayerGlow.cover)
                  ? [
                      BoxShadow(
                        color: accent.withValues(alpha: .32),
                        blurRadius: 36,
                        offset: const Offset(0, 12),
                      ),
                      const BoxShadow(
                        color: Colors.black26,
                        blurRadius: 20,
                        offset: Offset(0, 9),
                      ),
                    ]
                  : null,
            ),
            child: CachedImage(
              imageUrl: art,
              borderRadius: size * .045,
              pWidth: 960,
              pHeight: 960,
            ),
          ),
        ),
      ),
    );
  }

  Widget _metadata(BuildContext context, WidgetRef ref) {
    final song = media;
    final online = song != null && !song.id.startsWith('file:');
    final liked = online && ref.watch(likedSongsProvider).contains(song.id);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song?.title ?? '未在播放',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              _ArtistLink(
                song: song,
                child: Text(
                  [
                    song?.artist ?? '请选择一首歌曲',
                    if (song?.album?.isNotEmpty ?? false) song!.album!,
                  ].join(' — '),
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
            ],
          ),
        ),
        if (online) ...[
          IconButton(
            tooltip: liked ? '取消喜欢' : '喜欢歌曲',
            onPressed: () =>
                ref.read(likedSongsProvider.notifier).toggleLike(song.id),
            icon: MotionFavoriteScale(
              isLiked: liked,
              child: Icon(
                liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              ),
            ),
          ),
          IconButton(
            tooltip: '歌曲评论',
            onPressed: () => showSongCommentsSheet(
              context,
              songId: song.id,
              songTitle: song.title,
            ),
            icon: const Icon(Icons.forum_outlined, size: 21),
          ),
        ],
        if (song != null) ...[
          ReloadAudioButton(handler: handler, iconSize: 21),
          SongMoreButton(song: song),
        ],
      ],
    );
  }

  Widget _seek() {
    final song = media;
    final lines = lyrics.value ?? const <LyricLine>[];
    final offset = options.offsetFor(song?.id);
    return PlaybackSeekBar(
      key: ValueKey(song?.id),
      handler: handler,
      fallback: song?.duration ?? Duration.zero,
      apple: true,
      lines: options.enabled(AppleOption.preview) ? lines : const [],
      offset: offset,
      center: StreamBuilder<SongPlayInfo?>(
        stream: handler.playInfoStream,
        initialData: handler.currentPlayInfo,
        builder: (context, info) => InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => showAudioQualitySheet(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text(
              song?.id.startsWith('file:') == true
                  ? '本地'
                  : audioQualityShortLabel(
                      info.data?.level ?? NeteaseApiService().audioLevel,
                    ),
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
          ),
        ),
      ),
    );
  }

  Widget _toggle(String tip, IconData icon, bool active, VoidCallback tap) =>
      IconButton(
        tooltip: tip,
        onPressed: tap,
        icon: Icon(icon, size: 20),
        style: IconButton.styleFrom(
          foregroundColor: active ? const Color(0xff202027) : Colors.white70,
          backgroundColor: active ? Colors.white70 : Colors.white10,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          minimumSize: const Size.square(34),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      );

  Widget _transport(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: handler.diceEnabled ? '骰子模式' : '播放模式',
          onPressed: handler.changeLoopMode,
          icon: Icon(
            handler.diceEnabled
                ? Icons.casino_rounded
                : playback?.shuffleMode == AudioServiceShuffleMode.all
                ? Icons.shuffle_rounded
                : playback?.repeatMode == AudioServiceRepeatMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            size: 19,
          ),
        ),
        IconButton(
          tooltip: '上一首',
          onPressed: handler.skipToPrevious,
          icon: const Icon(Icons.fast_rewind_rounded, size: 36),
        ),
        IconButton(
          tooltip: playing ? '暂停' : '播放',
          onPressed: handler.toggle,
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 160),
            child: Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              key: ValueKey(playing),
              size: 48,
            ),
          ),
        ),
        IconButton(
          tooltip: '下一首',
          onPressed: handler.skipToNext,
          icon: const Icon(Icons.fast_forward_rounded, size: 36),
        ),
        IconButton(
          tooltip: '播放列表',
          onPressed: () => showPlayQueueSheet(context),
          icon: const Icon(Icons.queue_music_rounded, size: 21),
        ),
      ],
    ),
  );
}

final ThemeData _kAppleSettingsDrawerTheme = ThemeData(
  useMaterial3: true,
  brightness: Brightness.dark,
  fontFamily: 'NotoSansSC',
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xffa6afff),
    brightness: Brightness.dark,
  ),
);

Future<void> _appleSettings(BuildContext context) {
  final motion = MotionTheme.maybeOf(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭沉浸设置',
    barrierColor: MediaQuery.sizeOf(context).width >= 820
        ? Colors.transparent
        : Colors.black26,
    transitionDuration: motion.dialogTransition,
    transitionBuilder: (ctx, animation, _, child) {
      final m = MotionTheme.of(ctx);
      if (m.isReduced) return child;
      final spring = m.spring(MotionScene.dialog);
      return AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (_, c) {
          final t = animation.value.clamp(0.0, 1.0);
          final curve = animation.status == AnimationStatus.reverse
              ? MotionCurves.effectsFast
              : spring;
          final progress = curve.transform(t);
          return FractionalTranslation(
            translation: Offset(progress - 1.0, 0),
            child: c,
          );
        },
      );
    },
    pageBuilder: (_, _, _) => Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Theme(
          data: _kAppleSettingsDrawerTheme,
          child: Md3eLiquidGlass(
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(24),
            ),
            blurSigma: 28,
            opacity: 0.62,
            tintColor: const Color(0xff1b1b22),
            child: Material(
              color: Colors.transparent,
              child: SafeArea(
            child: Consumer(
              builder: (context, ref, _) {
                final opts = ref.watch(appleOptionsProvider);
                final controller = ref.read(appleOptionsProvider.notifier);
                final id = ref.watch(mediaItemProvider).value?.id;
                final mode = opts[AppleOption.background];
                Widget entry(AppleOption key) {
                  final value = opts[key];
                  void update(int v) => controller.set(key, v);
                  if (key.labels.isNotEmpty) {
                    return ListTile(
                      title: Text(key.label),
                      trailing: DropdownButton<int>(
                        value: value,
                        borderRadius: BorderRadius.circular(16),
                        underline: const SizedBox.shrink(),
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        items: [
                          for (final (i, label) in key.labels.indexed)
                            DropdownMenuItem(value: i, child: Text(label)),
                        ],
                        onChanged: (v) {
                          if (v != null) update(v);
                        },
                      ),
                    );
                  }
                  if (key.max == 1) {
                    return SwitchListTile(
                      title: Text(key.label),
                      subtitle: key == AppleOption.karaoke
                          ? const Text('有逐字时间时跟唱，其他歌词按行渐亮')
                          : null,
                      value: value == 1,
                      onChanged: (v) => update(v ? 1 : 0),
                    );
                  }
                  return _optionSlider(
                    key.label,
                    value,
                    key.min,
                    key.max,
                    update,
                    ms: key == AppleOption.offset,
                  );
                }

                return Column(
                  children: [
                    ListTile(
                      title: const Text(
                        '沉浸设置',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        children: [
                          if (desktopPlayer &&
                              MediaQuery.sizeOf(context).width >= 820)
                            entry(AppleOption.view),
                          entry(AppleOption.background),
                          if (mode < 2) entry(AppleOption.quality),
                          if (mode == 0 || mode == 2) entry(AppleOption.rate),
                          if (mode == 2) entry(AppleOption.drift),
                          if (mode == 3) entry(AppleOption.blurRadius),
                          if (Platform.isWindows &&
                              (mode == 0 || mode == 2 || mode == 3))
                            entry(AppleOption.reactive),
                          entry(AppleOption.dim),
                          const Divider(),
                          ListTile(
                            title: const Text('歌词动效与光效'),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => showEffects(context),
                          ),
                          for (final k in [
                            AppleOption.karaoke,
                            AppleOption.roman,
                            AppleOption.romanSweep,
                            AppleOption.preview,
                            AppleOption.depth,
                            AppleOption.scroll,
                            AppleOption.alignment,
                            AppleOption.font,
                            AppleOption.bold,
                            AppleOption.originalSize,
                            AppleOption.translationSize,
                            AppleOption.romanSize,
                            AppleOption.duet,
                            AppleOption.duetSize,
                            AppleOption.backgroundSize,
                          ]) ...[
                            entry(k),
                            if (k == AppleOption.font && opts[k] == 6) ...[
                              for (final (index, name) in opts.fonts.indexed)
                                ListTile(
                                  title: Text(
                                    name,
                                    style: TextStyle(fontFamily: name),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  leading: IconButton(
                                    tooltip: '上移',
                                    icon: const Icon(Icons.arrow_upward_rounded),
                                    onPressed: index == 0
                                        ? null
                                        : () {
                                            final copy = [...opts.fonts]
                                              ..removeAt(index);
                                            copy.insert(index - 1, name);
                                            controller.setFonts(copy);
                                          },
                                  ),
                                  trailing: IconButton(
                                    tooltip: '移除',
                                    icon: const Icon(Icons.close_rounded),
                                    onPressed: () => controller.setFonts(
                                      [...opts.fonts]..removeAt(index),
                                    ),
                                  ),
                                ),
                              ListTile(
                                title: const Text('添加本机字体'),
                                subtitle: const Text('从上到下依次补齐缺失的字符'),
                                leading: const Icon(Icons.add_rounded),
                                onTap: () async {
                                  final font = await pickPlayerFont(context);
                                  if (context.mounted &&
                                      font != null &&
                                      !opts.fonts.contains(font)) {
                                    controller.setFonts([...opts.fonts, font]);
                                  }
                                },
                              ),
                            ],
                          ],
                          const Divider(),
                          entry(AppleOption.offset),
                          if (id != null)
                            _optionSlider(
                              '本曲偏移',
                              opts.values['song:$id'] ?? 0,
                              -100,
                              100,
                              (v) => controller.songOffset(id, v),
                              ms: true,
                            ),
                          ListTile(
                            title: Text(
                              '合计偏移  ${opts.offsetFor(id).inMilliseconds} 毫秒',
                            ),
                            subtitle: const Text('正值提前显示，负值延后显示'),
                          ),
                          ListTile(
                            title: const Text('重新加载歌词'),
                            leading: const Icon(Icons.refresh_rounded),
                            onTap: () {
                              ref.invalidate(getMediaLyricProvider);
                              Navigator.pop(context);
                            },
                          ),
                          TextButton(
                            onPressed: controller.reset,
                            child: const Text('恢复默认样式与全局偏移'),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          ),
        ),
      ),
    ),
    ),
  );
}

Widget _optionSlider(
  String label,
  int value,
  int min,
  int max,
  ValueChanged<int> update, {
  bool ms = false,
}) => ListTile(
  title: Text('$label   ${ms ? "${value * 100} 毫秒" : value}'),
  subtitle: Slider(
    value: value.toDouble(),
    min: min.toDouble(),
    max: max.toDouble(),
    divisions: max - min,
    onChanged: (v) {
      if (v.round() != value) update(v.round());
    },
  ),
);
