import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../common/player_keys.dart' show desktopPlayer;
import '../pages/main/main_page.dart';
import '../pages/main/provider.dart';
import 'app_pages.dart';
import 'app_router.dart';

final routerProvider = Provider.autoDispose<GoRouter>((ref) {
  final routerKey = GlobalKey<NavigatorState>(debugLabel: 'routerKey');
  final shellKey = GlobalKey<NavigatorState>(debugLabel: 'shellKey');

  final router = GoRouter(
    navigatorKey: routerKey,
    debugLogDiagnostics: kDebugMode,
    initialLocation: AppRouter.splash,
    routes: [
      ShellRoute(
        routes: AppPages.shellRouter,
        navigatorKey: shellKey,
        builder: (BuildContext context, GoRouterState state, Widget child) =>
            MainPage(child: child),
      ),
      ...AppPages.rootRouter,
    ],
  );
  router.routerDelegate.addListener(() {
    final currentPath = router.state.path ?? '';
    if (!desktopPlayer && currentPath == AppRouter.play) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(currentRouterPathProvider.notifier).setPath(currentPath);
    });
  });
  ref.onDispose(router.dispose);
  return router;
});
