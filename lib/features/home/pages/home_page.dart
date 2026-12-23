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
import 'package:grain_video/features/home/providers/home_providers.dart';
import 'package:grain_video/features/home/widgets/continue_watching_section.dart';
import 'package:grain_video/features/home/widgets/latest_sections.dart';
import 'package:grain_video/core/constants/log_tags.dart';

/// 首页（设计稿「首页」4:31，无 AppBar）：
/// 继续观看 hero → 追更提醒 → 各插件「最近更新」两列网格 → 底部导航。
///
/// 数据源常驻缓存：切底部 tab 不重新拉取，下拉手势统一刷新。
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  /// 下拉刷新：继续观看 + 追更提醒 + 各扩展最新列表并发重拉。
  Future<void> _refresh(WidgetRef ref) async {
    try {
      await Future.wait([
        ref.refresh(recentWatchProvider.future),
        ref.refresh(followsProvider.future),
        // 每个已装扩展一个分区，逐个重拉（单源失败由该分区错误态兜住）。
        for (final e in ref.read(pluginManagerProvider))
          ref.refresh(pluginLatestProvider(e.info.package).future),
      ]);
    } on Object catch (e) {
      // RefreshIndicator 不会消费 onRefresh 的错误；这里兜底留痕，
      // 失败本身由各分区的错误态呈现。
      AppLogger.w(LogTag.home, 'refresh failed', e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plugins = ref.watch(pluginManagerProvider);
    // 追更新鲜化：每会话一次后台静默刷新追番总集数（「有更新」徽标数据源）。
    scheduleFollowsRefresh(ref);

    // Sliver 懒构建（K-08）：整页一个滚动视图，各源分区的瀑布流只在本区
    // 进入视口时才构建/布局，不再「N 源 × 12 卡」同帧全量布局。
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
            else
              // 用户 2026-12-13：每个已安装扩展各出一个「最近更新」分区，
              // 各自独立懒加载（慢源不拖首屏，装几个源就出几个分区）。
              for (final entry in plugins)
                SourceLatestSection(
                  package: entry.info.package,
                  name: entry.info.name,
                ),
            const SliverToBoxAdapter(
              child: SizedBox(height: AppBottomNav.totalHeight),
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
