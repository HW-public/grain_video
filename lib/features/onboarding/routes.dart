import 'package:go_router/go_router.dart';

import 'package:grain_video/core/nav/material_go_route.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/features/onboarding/pages/onboarding_page.dart';

/// 首次引导路由（壳外全屏，仅首启可见）。
abstract final class OnboardingRoutes {
  static const String page = AppRoutes.onboarding;
}

final List<RouteBase> onboardingRoutes = [
  MaterialGoRoute(
    path: OnboardingRoutes.page,
    builder: (context, state) => const OnboardingPage(),
  ),
];
