import 'dart:async';

import 'package:mikazsukis_playlist/common/listen_together_service.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/pages/home/provider.dart';
import 'package:mikazsukis_playlist/pages/user/provider.dart';
import 'package:mikazsukis_playlist/router/app_router.dart';
import 'package:mikazsukis_playlist/widgets/md3e_components.dart';
import 'package:mikazsukis_playlist/widgets/player_sheets.dart';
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

  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _captchaController = TextEditingController();
  final TextEditingController _cookieController = TextEditingController();

  String? _qrUrl;
  String _qrStatus = '正在生成登录二维码...';
  Timer? _qrTimer;
  int _qrEpoch = 0;
  bool _loading = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _cookieController.text = NeteaseApiService().cookie;
    _initQrLogin();
  }

  @override
  void dispose() {
    _qrEpoch++;
    _qrTimer?.cancel();
    _phoneController.dispose();
    _captchaController.dispose();
    _cookieController.dispose();
    super.dispose();
  }

  Future<void> _initQrLogin() async {
    final epoch = ++_qrEpoch;
    _qrTimer?.cancel();
    _qrTimer = null;
    setState(() {
      _qrUrl = null;
      _qrStatus = '正在生成登录二维码...';
    });
    try {
      final api = NeteaseApiService();
      final key = await api.getQrKey();
      if (!mounted || epoch != _qrEpoch || _tabIndex != 0) return;
      if (key == null || key.isEmpty) {
        setState(() => _qrStatus = '获取二维码失败，请点击刷新重试');
        return;
      }
      final url = await api.createQrUrl(key);
      if (!mounted || epoch != _qrEpoch || _tabIndex != 0) return;
      if (url == null || url.isEmpty) {
        setState(() => _qrStatus = '创建二维码失败，请点击刷新重试');
        return;
      }
      setState(() {
        _qrUrl = url;
        _qrStatus = '请使用网易云音乐 App 扫码登录';
      });
      _qrTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
        if (!mounted || epoch != _qrEpoch || _tabIndex != 0) {
          _qrTimer?.cancel();
          return;
        }
        try {
          final res = await api.checkQr(key);
          if (!mounted || epoch != _qrEpoch) return;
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
      if (mounted && epoch == _qrEpoch) {
        setState(() => _qrStatus = '网络异常，请检查网络连接后点击刷新');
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
      debugPrint('sendCaptcha failed: $e');
      if (mounted) setState(() => _feedback = '发送验证码失败，请检查网络连接后重试');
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
      debugPrint('loginCellphone failed: $e');
      if (mounted) setState(() => _feedback = '登录失败，请检查手机号、验证码及网络连接');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loginCookie() async {
    final raw = _cookieController.text.trim();
    if (raw.isEmpty) {
      setState(() => _feedback = '请输入 Cookie（包含 MUSIC_U=...）');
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
        setState(() => _feedback = '未能验证该 Cookie，请确认包含有效的 MUSIC_U 字段');
      }
    } catch (e) {
      debugPrint('loginCookie failed: $e');
      if (mounted) setState(() => _feedback = '验证失败，请确认登录凭据格式正确且网络正常');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onLoginSuccess() {
    if (!mounted) return;
    ref.invalidate(listenTogetherProvider);
    ref.invalidate(likedSongsProvider);
    ref.invalidate(newAlbumProvider);
    ref.invalidate(userLibraryProvider);
    context.go(AppRouter.home);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: Center(
          child: Md3eFloatingBackButton(
            onPressed: () => context.go(AppRouter.home),
          ),
        ),
        title: const Text("登录月律"),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SegmentedButton<int>(
                        showSelectedIcon: false,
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
                          if (next == 0) {
                            _initQrLogin();
                          } else {
                            _qrEpoch++;
                            _qrTimer?.cancel();
                            _qrTimer = null;
                          }
                        },
                      ),
                    const SizedBox(height: 24),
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
                      const SizedBox(height: 16),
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
                      const SizedBox(height: 18),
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
                      const SizedBox(height: 18),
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
      ),
    );
  }
}
