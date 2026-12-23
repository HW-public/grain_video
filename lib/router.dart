import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/app_shell.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/features/downloads/routes.dart';
import 'package:grain_video/features/extensions/routes.dart';
import 'package:grain_video/features/home/routes.dart';
import 'package:grain_video/features/me/routes.dart';
import 'package:grain_video/features/onboarding/routes.dart';
import 'package:grain_video/features/player/routes.dart';
import 'package:grain_video/features/search/routes.dart';

/// 应用级路由（app 层聚合各 feature 路由）。
///
/// home / search / me 三个一级页包在 [StatefulShellRoute] 里共用
/// [HeHeAppShell]（单个 Scaffold + 底部导航，切换不跳动）；
/// 详情 / 播放器 / 扩展管理 / 「我的」全部二级页为压栈页，无底部导航。
GoRouter buildAppRouter({String? initialLocation}) {
  final navigatorKey = GlobalKey<NavigatorState>();
  appRootNavigatorKey = navigatorKey;
  return GoRouter(
    navigatorKey: navigatorKey,
    initialLocation: initialLocation,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            HeHeAppShell(shell: navigationShell),
        branches: [
          StatefulShellBranch(routes: homeRoutes),
          StatefulShellBranch(routes: searchRoutes),
          StatefulShellBranch(routes: meRoutes),
        ],
      ),
      ...sourceRoutes,
      ...playerRoutes,
      ...extensionsRoutes,
      ...meSubRoutes,
      ...downloadsRoutes,
      ...onboardingRoutes,
    ],
    // 未匹配/深链失效时不落到 go_router 默认错误屏：给主题化提示 + 回首页。
    errorPageBuilder: (context, state) => MaterialPage<void>(
      key: state.pageKey,
      name: state.name,
      arguments: state.extra,
      restorationId: state.pageKey.value,
      child: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 48,
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 12),
              Text(FlutterI18n.translate(context, 'error.unknown')),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => context.go(AppRoutes.home),
                child: Text(FlutterI18n.translate(context, 'common.backHome')),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 应用默认路由实例。
final appRouter = buildAppRouter();
