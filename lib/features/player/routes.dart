import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/routes.dart';
import 'pages/player_page.dart';
import 'providers/player_providers.dart';

/// 播放页路由（详情页已并入）。入参走 queryParams：
/// src（插件 package）+ bangumi（条目 url）必填；ep（剧集 url）可选——
/// 缺省时进页自动选集（优先历史续播集，否则第一集）；title 仅作占位标题。
abstract final class PlayerRoutes {
  static const String player = AppRoutes.player;
}

final List<RouteBase> playerRoutes = [
  GoRoute(
    path: PlayerRoutes.player,
    // 用户拍板 2026-12-01：主页/列表 → 播放页加自定义过渡——
    // 280ms 淡入 + 0.96→1 轻放大，出页反向播放；默认推页动画偏「生硬」，
    // 且播放页自带加载态，淡入能自然盖住起播空白。
    pageBuilder: (context, state) {
      final q = state.uri.queryParameters;
      return CustomTransitionPage<void>(
        key: state.pageKey,
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
              child: child,
            ),
          );
        },
        child: PlayerPage(
          args: PlayerArgs(
            ep: q['ep'] ?? '',
            src: q['src'] ?? '',
            title: q['title'] ?? '',
            bangumi: q['bangumi'] ?? '',
            cover: q['cover'] ?? '',
            heroTag: q['htag'] ?? '',
          ),
        ),
      );
    },
  ),
];
