import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/nav/material_go_route.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/features/me/pages/about_page.dart';
import 'package:grain_video/features/me/pages/appearance_page.dart';
import 'package:grain_video/features/me/pages/cache_clear_page.dart';
import 'package:grain_video/features/me/pages/favorites_page.dart';
import 'package:grain_video/features/me/pages/feedback_page.dart';
import 'package:grain_video/features/me/pages/follows_page.dart';
import 'package:grain_video/features/me/pages/help_center_page.dart';
import 'package:grain_video/features/me/pages/licenses_page.dart';
import 'package:grain_video/features/me/pages/license_detail_page.dart';
import 'package:grain_video/features/me/data/license_entries.dart';
import 'package:grain_video/features/me/pages/logs_page.dart';
import 'package:grain_video/features/me/pages/me_page.dart';
import 'package:grain_video/features/me/pages/network_proxy_page.dart';
import 'package:grain_video/features/me/pages/watch_history_page.dart';

/// 「我的」feature 路由：一级页挂在 /me 子路径下，由 lib/router.dart 聚合。
/// 二级页（meSubRoutes）与扩展管理同待遇——压栈全屏、无底部导航。
abstract final class MeRoutes {
  static const String page = AppRoutes.me;
  static const String history = AppRoutes.meHistory;
  static const String favorites = AppRoutes.meFavorites;
  static const String downloads = AppRoutes.downloads;
  static const String follows = AppRoutes.meFollows;
  static const String settingsAppearance = AppRoutes.meSettingsAppearance;
  static const String settingsProxy = AppRoutes.meSettingsProxy;
  static const String settingsCache = AppRoutes.meSettingsCache;
  static const String about = AppRoutes.meAbout;
  static const String help = AppRoutes.meHelp;
  static const String feedback = AppRoutes.meFeedback;
  static const String licenses = AppRoutes.meLicenses;
  static String licenseDetailFor(String id) => '$licenses/$id';
  static const String logs = AppRoutes.meLogs;
}

/// 一级「我的」页（壳内分支，挂底部导航）。
final List<RouteBase> meRoutes = [
  MaterialGoRoute(
    path: MeRoutes.page,
    builder: (context, state) => const MePage(),
  ),
];

/// 「我的」全部二级页（壳外压栈，无底部导航，与扩展管理一致）。
final List<RouteBase> meSubRoutes = [
  MaterialGoRoute(
    path: MeRoutes.history,
    builder: (context, state) => const WatchHistoryPage(),
  ),
  MaterialGoRoute(
    path: MeRoutes.favorites,
    builder: (context, state) => const FavoritesPage(),
  ),
  MaterialGoRoute(
    path: MeRoutes.follows,
    builder: (context, state) => const FollowsPage(),
  ),
  MaterialGoRoute(
    path: MeRoutes.settingsAppearance,
    builder: (context, state) => const AppearancePage(),
  ),
  MaterialGoRoute(
    path: MeRoutes.settingsProxy,
    builder: (context, state) => const NetworkProxyPage(),
  ),
  MaterialGoRoute(
    path: MeRoutes.settingsCache,
    builder: (context, state) => const CacheClearPage(),
  ),
  MaterialGoRoute(
    path: MeRoutes.about,
    builder: (context, state) => const AboutPage(),
  ),
  MaterialGoRoute(
    path: MeRoutes.help,
    builder: (context, state) => const HelpCenterPage(),
  ),
  MaterialGoRoute(
    path: MeRoutes.feedback,
    builder: (context, state) => const FeedbackPage(),
  ),
  MaterialGoRoute(
    path: MeRoutes.licenses,
    builder: (context, state) => const LicensesPage(),
  ),
  MaterialGoRoute(
    path: '${MeRoutes.licenses}/:id',
    builder: (context, state) {
      final entry = LicenseEntries.byId(state.pathParameters['id'] ?? '');
      if (entry == null) {
        return Scaffold(
          appBar: AppBar(),
          body: Center(
            child: Text(FlutterI18n.translate(context, 'error.unknown')),
          ),
        );
      }
      return LicenseDetailPage(entry: entry);
    },
  ),
  MaterialGoRoute(
    path: MeRoutes.logs,
    builder: (context, state) => const LogsPage(),
  ),
];
