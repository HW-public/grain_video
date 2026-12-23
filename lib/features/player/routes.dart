import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/constants/route_queries.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/theme/predictive_back_page_transitions.dart';
import 'package:grain_video/features/player/pages/player_page.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';

/// 播放页路由（详情页已并入）。入参走 queryParams：
/// src（插件 package）+ bangumi（条目 url）必填；ep（剧集 url）可选——
/// 缺省时进页自动选集（优先历史续播集，否则第一集）；title 仅作占位标题。
abstract final class PlayerRoutes {
  static const String player = AppRoutes.player;
}

final List<RouteBase> playerRoutes = [
  GoRoute(
    path: PlayerRoutes.player,
    // 主页/列表 → 播放页只做淡入，缩放交给 Hero 完成。
    // 整页 ScaleTransition 会让 Hero 落点随页面缩放漂移（飞行结束对不齐
    // 视频区，能看到一跳），故不再叠加页面缩放。
    // 边缘手势返回走跟手缩小+圆角，全程保留视频层不销毁。
    pageBuilder: (context, state) {
      final q = state.uri.queryParameters;
      return CustomTransitionPage<void>(
        key: state.pageKey,
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return PredictiveBackTransition(
            route: ModalRoute.of(context)! as PageRoute<dynamic>,
            animation: animation,
            child: child,
          );
        },
        child: PlayerPage(
          args: PlayerArgs(
            ep: q[RouteQueryKeys.ep] ?? '',
            src: q[RouteQueryKeys.src] ?? '',
            title: q[RouteQueryKeys.title] ?? '',
            bangumi: q[RouteQueryKeys.bangumi] ?? '',
            cover: q[RouteQueryKeys.cover] ?? '',
            heroTag: q[RouteQueryKeys.htag] ?? '',
          ),
        ),
      );
    },
  ),
];
