import 'package:go_router/go_router.dart';

import 'package:grain_video/core/nav/material_go_route.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/features/downloads/pages/downloads_page.dart';

/// 下载管理路由（壳外压栈）。
abstract final class DownloadsRoutes {
  static const String page = AppRoutes.downloads;
}

final List<RouteBase> downloadsRoutes = [
  MaterialGoRoute(
    path: DownloadsRoutes.page,
    builder: (context, state) =>
        DownloadsPage(enqueueQuery: state.uri.queryParameters),
  ),
];
