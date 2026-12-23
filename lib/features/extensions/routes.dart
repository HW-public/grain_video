import 'package:go_router/go_router.dart';

import 'package:grain_video/core/nav/material_go_route.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/features/extensions/pages/extensions_page.dart';
import 'package:grain_video/features/extensions/pages/extensions_repo_page.dart';

/// 扩展管理路由。
abstract final class ExtensionsRoutes {
  static const String page = AppRoutes.extensions;
  static const String repo = AppRoutes.extensionsRepo;
}

final List<RouteBase> extensionsRoutes = [
  MaterialGoRoute(
    path: ExtensionsRoutes.page,
    builder: (context, state) => const ExtensionsPage(),
  ),
  MaterialGoRoute(
    path: ExtensionsRoutes.repo,
    builder: (context, state) => const ExtensionsRepoPage(),
  ),
];
