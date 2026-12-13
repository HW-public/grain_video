import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routes.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/async_view.dart';
import '../../../extension/plugin_manager.dart';
import '../providers/home_providers.dart';
import '../widgets/continue_watching_section.dart';
import '../widgets/latest_sections.dart';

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
      AppLogger.w('home', 'refresh failed', e);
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
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(
            top: AppTokens.space2,
            bottom: AppTokens.space6,
          ),
          children: [
            // 用户拍板（2026-11-24）：追更提醒并入继续观看轮播（徽标形态），不再单列。
            const ContinueWatchingSection(),
            if (plugins.isEmpty)
              const _NoPlugins()
            else
              // 用户 2026-12-13：每个已安装扩展各出一个「最近更新」分区，
              // 各自独立懒加载（慢源不拖首屏，装几个源就出几个分区）。
              const LatestSections(),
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
            onPressed: () => context.push(AppRoutes.extensions),
            child: Text(FlutterI18n.translate(context, 'home.goExtensions')),
          ),
        ],
      ),
    );
  }
}
