/// 全应用路由路径常量（core 层，纯字符串无业务依赖）。
///
/// 规则：feature 页面之间跳转一律用这里的常量，禁止 import 其它 feature
/// 的 routes.dart（check_imports 会拦）。feature 只导出自己的
/// `xxxRoutes` 列表，由 lib/router.dart（app 层）聚合。
abstract final class AppRoutes {
  static const home = '/';
  static const search = '/search';
  static const source = '/source';
  static const downloads = '/downloads';

  /// 播放页（详情页已并入本页：视频 + 条目信息/选集/简介）。
  static const player = '/player';
  static const me = '/me';
  static const meHistory = '/me/history';
  static const meFavorites = '/me/favorites';
  static const meFollows = '/me/follows';
  static const meSettingsAppearance = '/me/settings/appearance';
  static const meSettingsProxy = '/me/settings/proxy';
  static const meSettingsCache = '/me/settings/cache';
  static const meAbout = '/me/about';
  static const meHelp = '/me/help';
  static const meFeedback = '/me/feedback';
  static const meLicenses = '/me/licenses';
  static const meLogs = '/me/logs';
  static const onboarding = '/onboarding';
  static const extensions = '/extensions';
  static const extensionsRepo = '/extensions/repo';
}
