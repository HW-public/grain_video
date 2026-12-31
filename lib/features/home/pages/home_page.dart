import 'dart:async';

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
/// 继续观看 hero → 分类 Tab（推荐 / 电影 / 综艺）→ 当前 Tab 的顺序分批
/// 海报网格 → 底部导航。
///
/// 推荐 = 各扩展 latest 第 1 页；电影 / 综艺 = 各支持扩展 category 第 1 页。
/// 严格按源顺序逐源加载，每次展示 10 条：当前扩展取尽才换下一个。切底部
/// tab 保留缓存不重新拉取；下拉手势清缓存后从第一个源重新加载；触底追加。
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _scrollController = ScrollController();

  /// 距底部多少像素内触发预加载下一批。
  static const double _preloadTriggerPx = 600;

  bool _fillScheduled = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_maybeLoadMore);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _maybeLoadMore() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.extentAfter < _preloadTriggerPx) {
      final tab = ref.read(homeTabProvider);
      unawaited(ref.read(homeFeedProvider(tab).notifier).loadMore());
    }
  }

  /// 首屏/切 Tab 后内容可能不足一屏，主动补齐直到铺满视口或源吃尽。
  void _scheduleFillCheck() {
    if (_fillScheduled) return;
    _fillScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fillScheduled = false;
      if (!mounted) return;
      _maybeLoadMore();
    });
  }

  Future<void> _refresh() async {
    try {
      final tab = ref.read(homeTabProvider);
      await Future.wait([
        ref.refresh(recentWatchProvider.future),
        ref.refresh(followsProvider.future),
        refreshHomeFeed(ref, tab),
      ]);
    } on Object catch (e) {
      // RefreshIndicator 不会消费 onRefresh 的错误；这里兜底留痕，
      // 失败本身由顺序分批区的错误态呈现。
      AppLogger.w(LogTag.home, 'refresh failed', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plugins = ref.watch(pluginManagerProvider);
    // 选中 Tab 状态也要触发 build 末尾的视口填充检查。
    ref.watch(homeTabProvider);
    // 追更新鲜化：每会话一次后台静默刷新追番总集数（「有更新」徽标数据源）。
    scheduleFollowsRefresh(ref);
    _scheduleFillCheck();

    return Scaffold(
      // 页面底交给主题 scaffoldBackgroundColor（亮=pageBg / 暗=darkBg）。
      body: RefreshIndicator(
        color: Theme.of(context).colorScheme.primary,
        onRefresh: _refresh,
        child: CustomScrollView(
          controller: _scrollController,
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
