import 'package:bujuan_music/common/netease_api_service.dart';
import 'package:bujuan_music/pages/home/provider.dart';
import 'package:bujuan_music/pages/main/provider.dart';
import 'package:bujuan_music/pages/user/provider.dart';
import 'package:bujuan_music/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class SettingPage extends ConsumerStatefulWidget {
  const SettingPage({super.key});

  @override
  ConsumerState<SettingPage> createState() => _SettingPageState();
}

class _SettingPageState extends ConsumerState<SettingPage> {
  late final TextEditingController _apiController;
  String _audioLevel = NeteaseApiService().audioLevel;
  bool _testing = false;
  String? _statusText;
  bool _statusOk = false;

  static const _levels = {
    'standard': '标准音质 (128k)',
    'higher': '较高音质 (192k)',
    'exhigh': '极高音质 (320k)',
    'lossless': '无损音质 (FLAC)',
    'hires': 'Hi-Res 高解析度',
  };

  @override
  void initState() {
    super.initState();
    _apiController = TextEditingController(text: NeteaseApiService().baseUrl);
  }

  @override
  void dispose() {
    _apiController.dispose();
    super.dispose();
  }

  Future<void> _saveAndTest() async {
    setState(() {
      _testing = true;
      _statusText = null;
    });
    await NeteaseApiService().setBaseUrl(_apiController.text);
    final (ok, msg) = await NeteaseApiService().testConnection();
    if (!mounted) return;
    setState(() {
      _testing = false;
      _statusOk = ok;
      _statusText = msg;
    });
    if (ok) {
      ref.invalidate(newAlbumProvider);
      ref.invalidate(userLibraryProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final themeMode = ref.watch(themeModeProvider);

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      children: [
        Text(
          '设置',
          style: Theme.of(context)
              .textTheme
              .headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 18),

        // api-enhanced Server Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'NeteaseCloudMusicApiEnhanced 服务地址',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  '本项目已切换至 api-enhanced REST 接口。你可以在本机运行 npx @neteasecloudmusicapienhanced/api（默认 http://127.0.0.1:3000）或填写自建公网地址。',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _apiController,
                  decoration: const InputDecoration(
                    hintText: 'http://127.0.0.1:3000',
                    prefixIcon: Icon(Icons.dns_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: _testing ? null : _saveAndTest,
                      icon: _testing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check_rounded, size: 18),
                      label: const Text('保存并测试连接'),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: () => context.push(AppRouter.login),
                      icon: const Icon(Icons.login_rounded, size: 18),
                      label: const Text('账号登录'),
                    ),
                  ],
                ),
                if (_statusText != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: _statusOk
                          ? cs.primaryContainer
                          : cs.errorContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _statusText!,
                      style: TextStyle(
                        color: _statusOk
                            ? cs.onPrimaryContainer
                            : cs.onErrorContainer,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Audio Quality Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '默认播放音质',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _levels.entries.map((entry) {
                    final selected = _audioLevel == entry.key;
                    return ChoiceChip(
                      label: Text(entry.value),
                      selected: selected,
                      shape: const StadiumBorder(),
                      onSelected: (_) async {
                        await NeteaseApiService().setAudioLevel(entry.key);
                        setState(() => _audioLevel = entry.key);
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Appearance Card
        Card(
          child: SwitchListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
            title: const Text(
              '深色模式',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(themeMode == ThemeMode.dark ? '已开启深色外观' : '当前为浅色外观'),
            value: themeMode == ThemeMode.dark,
            onChanged: (_) =>
                ref.read(themeModeProvider.notifier).toggleTheme(),
          ),
        ),
      ],
    );
  }
}
