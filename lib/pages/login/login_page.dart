import 'dart:async';

import 'package:bujuan_music/common/netease_api_service.dart';
import 'package:bujuan_music/pages/home/provider.dart';
import 'package:bujuan_music/pages/user/provider.dart';
import 'package:bujuan_music/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  int _tabIndex = 0; // 0: QR, 1: Phone, 2: Cookie

  late final TextEditingController _apiController;
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _captchaController = TextEditingController();
  final TextEditingController _cookieController = TextEditingController();

  String? _qrUrl;
  String _qrStatus = '点击刷新二维码';
  Timer? _qrTimer;
  bool _loading = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _apiController = TextEditingController(text: NeteaseApiService().baseUrl);
    _cookieController.text = NeteaseApiService().cookie;
    _initQrLogin();
  }

  @override
  void dispose() {
    _qrTimer?.cancel();
    _apiController.dispose();
    _phoneController.dispose();
    _captchaController.dispose();
    _cookieController.dispose();
    super.dispose();
  }

  Future<void> _applyApiUrl() async {
    await NeteaseApiService().setBaseUrl(_apiController.text);
    final (ok, msg) = await NeteaseApiService().testConnection();
    if (!mounted) return;
    setState(() => _feedback = msg);
    if (ok && _tabIndex == 0) {
      _initQrLogin();
    }
  }

  Future<void> _initQrLogin() async {
    _qrTimer?.cancel();
    setState(() {
      _qrUrl = null;
      _qrStatus = '正在从 api-enhanced 获取二维码...';
    });
    try {
      final api = NeteaseApiService();
      final key = await api.getQrKey();
      if (key == null || key.isEmpty) {
        setState(() => _qrStatus = '获取二维码 Key 失败，请检查 API 地址');
        return;
      }
      final url = await api.createQrUrl(key);
      if (url == null || url.isEmpty) {
        setState(() => _qrStatus = '创建二维码失败');
        return;
      }
      if (!mounted) return;
      setState(() {
        _qrUrl = url;
        _qrStatus = '请使用网易云音乐 App 扫码登录';
      });
      _qrTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
        try {
          final res = await api.checkQr(key);
          if (!mounted) return;
          if (res.code == 800) {
            _qrTimer?.cancel();
            setState(() => _qrStatus = '二维码已过期，请点击刷新');
          } else if (res.code == 802) {
            setState(() => _qrStatus = '已扫码，请在手机端确认登录');
          } else if (res.code == 803) {
            _qrTimer?.cancel();
            if (res.cookie.isNotEmpty) {
              await api.setCookie(res.cookie);
            }
            await api.fetchUserAccount();
            _onLoginSuccess();
          }
        } catch (_) {}
      });
    } catch (e) {
      if (mounted) {
        setState(() => _qrStatus = '连接 api-enhanced 失败，请确认服务已启动');
      }
    }
  }

  Future<void> _sendCaptcha() async {
    final phone = _phoneController.text.trim();
    if (phone.length < 11) {
      setState(() => _feedback = '请输入有效的 11 位手机号');
      return;
    }
    setState(() => _loading = true);
    try {
      final (_, msg) = await NeteaseApiService().sendCaptcha(phone);
      if (mounted) setState(() => _feedback = msg);
    } catch (e) {
      if (mounted) setState(() => _feedback = '发送验证码失败: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loginPhone() async {
    setState(() => _loading = true);
    try {
      final (ok, msg) = await NeteaseApiService().loginCellphone(
        phone: _phoneController.text.trim(),
        captcha: _captchaController.text.trim(),
      );
      if (!mounted) return;
      if (ok) {
        _onLoginSuccess();
      } else {
        setState(() => _feedback = msg);
      }
    } catch (e) {
      if (mounted) setState(() => _feedback = '登录失败: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loginCookie() async {
    final raw = _cookieController.text.trim();
    if (raw.isEmpty) {
      setState(() => _feedback = '请输入 Cookie（如 MUSIC_U=...）');
      return;
    }
    setState(() => _loading = true);
    try {
      await NeteaseApiService().setCookie(raw);
      final user = await NeteaseApiService().fetchUserAccount();
      if (!mounted) return;
      if (user != null) {
        _onLoginSuccess();
      } else {
        setState(() => _feedback = 'Cookie 已保存，但未能验证账号（请检查 API 地址或 Cookie 有效性）');
      }
    } catch (e) {
      if (mounted) setState(() => _feedback = '验证失败: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onLoginSuccess() {
    ref.invalidate(newAlbumProvider);
    ref.invalidate(userLibraryProvider);
    if (mounted) {
      context.go(AppRouter.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.go(AppRouter.home),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: const Text('登录 Bujuan'),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // API Server URL Quick Config
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _apiController,
                            decoration: const InputDecoration(
                              labelText: 'api-enhanced 服务地址',
                              hintText: 'http://127.0.0.1:3000',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: _applyApiUrl,
                          child: const Text('连接'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 0, label: Text('扫码登录')),
                        ButtonSegment(value: 1, label: Text('手机号')),
                        ButtonSegment(value: 2, label: Text('Cookie')),
                      ],
                      selected: {_tabIndex},
                      onSelectionChanged: (set) {
                        final next = set.first;
                        setState(() {
                          _tabIndex = next;
                          _feedback = null;
                        });
                        if (next == 0) _initQrLogin();
                      },
                    ),
                    const SizedBox(height: 22),
                    if (_tabIndex == 0) ...[
                      Center(
                        child: Container(
                          width: 210,
                          height: 210,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: _qrUrl != null
                              ? QrImageView(data: _qrUrl!)
                              : const Center(child: CircularProgressIndicator()),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _qrStatus,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: OutlinedButton.icon(
                          onPressed: _initQrLogin,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('刷新二维码'),
                        ),
                      ),
                    ] else if (_tabIndex == 1) ...[
                      TextField(
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          hintText: '输入手机号',
                          prefixIcon: Icon(Icons.phone_rounded),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _captchaController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                hintText: '短信验证码',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: _loading ? null : _sendCaptcha,
                            child: const Text('发送验证码'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _loading ? null : _loginPhone,
                        child: const Text('立即登录'),
                      ),
                    ] else ...[
                      TextField(
                        controller: _cookieController,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          hintText: '粘贴 MUSIC_U=... Cookie',
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _loading ? null : _loginCookie,
                        child: const Text('保存 Cookie 并登录'),
                      ),
                    ],
                    if (_feedback != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        _feedback!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: cs.primary, fontSize: 13),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
