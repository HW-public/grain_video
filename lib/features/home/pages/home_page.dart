import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/nav/push_guard.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_bottom_nav.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/home/providers/home_feed_providers.dart';
import 'package:grain_video/features/home/providers/home_providers.dart';
import 'package:grain_video/features/home/widgets/continue_watching_section.dart';
import 'package:grain_video/features/home/widgets/home_feed_section.dart';
import 'package:grain_video/features/home/widgets/home_tab_bar.dart';
import 'package:grain_video/core/constants/log_tags.dart';

/// 首页（设计稿「首页」4:31 / 286:4 / 286:906 / 286:540，无 AppBar）：
/// 继续观看 hero → 分类 Tab（推荐 / 电影 / 综艺）→ 当前 Tab 的跨扩展
/// 聚合海报网格 → 底部导航。
///
/// 推荐 = 各扩展 latest 第一页交错合并；电影 / 综艺 = 各支持扩展
/// category 第一页交错合并。数据源常驻缓存：切底部 tab 不重新拉取，
/// 下拉手势统一刷新。
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  /// 下拉刷新：继续观看 + 追更提醒 + 当前分类 Tab 的各源数据并发重拉。
  Future<void> _refresh(WidgetRef ref) async {
    try {
      final tab = ref.read(homeTabProvider);
      await Future.wait([
        ref.refresh(recentWatchProvider.future),
        ref.refresh(followsProvider.future),
        refreshHomeFeed(ref, tab),
      ]);
    } on Object catch (e) {
      // RefreshIndicator 不会消费 onRefresh 的错误；这里兜底留痕，
      // 失败本身由聚合区的错误态呈现。
      AppLogger.w(LogTag.home, 'refresh failed', e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plugins = ref.watch(pluginManagerProvider);
    // 追更新鲜化：每会话一次后台静默刷新追番总集数（「有更新」徽标数据源）。
    scheduleFollowsRefresh(ref);

    return Scaffold(
      // 页面底交给主题 scaffoldBackgroundColor（亮=pageBg / 暗=darkBg）。
      body: RefreshIndicator(
        color: Theme.of(context).colorScheme.primary,
        onRefresh: () => _refresh(ref),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            const SliverPadding(
              padding: EdgeInsets.only(top: AppTokens.space2),
              sliver: SliverToBoxAdapter(child: ContinueWatchingSection()),
            ),
            if (plugins.isEmpty)
              const SliverToBoxAdapter(child: _NoPlugins())
            else ...[
              const SliverToBoxAdapter(child: HomeTabBar()),
              const HomeFeedSection(),
            ],
            SliverToBoxAdapter(
              child: SizedBox(height: AppBottomNav.reserveHeight(context)),
            ),
          ],
        ),
      ),
    );
  }
}

/// 无插件空态（帧 4:31 无此态，按 lead 指示复用 core EmptyState 86:201 范式）。
class _NoPlugins extends StatelessWidget {
  const _NoPlugins();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.space4,
        AppTokens.space6,
        AppTokens.space4,
        AppTokens.space4,
      ),
      child: Column(
        children: [
          EmptyState(
            icon: Icons.extension_outlined,
            message: FlutterI18n.translate(context, 'home.noPlugins'),
          ),
          const SizedBox(height: AppTokens.space4),
          FilledButton.tonal(
            onPressed: () => pushOnce(context, AppRoutes.extensions),
            child: Text(FlutterI18n.translate(context, 'home.goExtensions')),
          ),
        ],
      ),
    );
  }
}
