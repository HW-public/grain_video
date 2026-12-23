import 'package:go_router/go_router.dart';

import 'package:grain_video/core/nav/material_go_route.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/features/home/pages/home_page.dart';

/// 首页路由。
abstract final class HomeRoutes {
  static const String page = AppRoutes.home;
}

final List<RouteBase> homeRoutes = [
  MaterialGoRoute(
    path: HomeRoutes.page,
    builder: (context, state) => const HomePage(),
  ),
];
