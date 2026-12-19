import 'package:mikazsukis_playlist/common/app_name.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/common/values/app_images.dart';
import 'package:mikazsukis_playlist/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    await Future.delayed(const Duration(milliseconds: 350));
    if (NeteaseApiService().hasCookie) {
      await NeteaseApiService().fetchUserAccount();
    }
    if (mounted) {
      context.replace(AppRouter.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surface,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Image.asset(AppImages.logo, width: 96, height: 96),
            ),
            const SizedBox(height: 16),
            Text(
              appDisplayName,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
