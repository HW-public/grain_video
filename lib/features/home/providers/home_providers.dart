import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/services/app_logger.dart';

import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/refresh_on_table_updates.dart';
import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/data/db/follows_repository.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/core/constants/log_tags.dart';

/// 最近观看历史（首页「继续观看」横滑条数据源）。
/// 常驻不自动销毁：切底部 tab 回来保持缓存，仅下拉刷新重新拉取。
/// 按已安装插件过滤：源卸载后条目播不了，不应再占 hero 位。
final recentWatchProvider = FutureProvider<List<WatchHistory>>((ref) async {
  final installed = ref.watch(installedPluginPackagesProvider);
  final repo = ref.watch(watchHistoryRepositoryProvider);
  refreshOnTableUpdates(ref, repo.watchUpdates());
  return repo.recent(limit: 20, sourcePackages: installed);
});

/// 追番列表（首页「追更提醒」数据源）。常驻缓存，同上。
final followsProvider = FutureProvider<List<Follow>>((ref) async {
  final installed = ref.watch(installedPluginPackagesProvider);
  final repo = ref.watch(followsRepositoryProvider);
  refreshOnTableUpdates(ref, repo.watchUpdates());
  return repo.list(sourcePackages: installed);
});

/// 单个源的 latest 第一页：首页「推荐」Tab 跨扩展聚合流按源独立加载的数据单元。
///
/// 每个已装扩展各持一个实例——加载互不阻塞、失败互不牵连，慢源不会再
/// 拖住首屏；每源只拉第一页（懒加载，不做无限翻页）。
///
/// autoDispose **不适用**：启动页预取（`main.dart`）用 `container.read(...future)`
/// 没有任何监听者，取到后实例会被下一轮调度释放、结果直接丢弃，首页还得重拉。
/// 不释放的代价可控——每源仅第一页（≤12 条），且源被卸载时 `select` 会切到
/// null 并清空列表。只 select 该包名对应的条目：其它插件的装/卸/改不再让
/// 全部源一起重算（K-11 的真实收益在 select，不在 autoDispose）。
/// 不自动重试：失败由聚合层单源跳过或页面手动刷新/重试处理。
/// riverpod 3 默认对失败 FutureProvider 指数退避重试 10 次，会拖住聚合流。
Duration? _noRetry(int retryCount, Object error) => null;

final pluginLatestProvider = FutureProvider.family<List<BangumiItem>, String>((
  ref,
  package,
) async {
  final entry = ref.watch(
    pluginManagerProvider.select(
      (entries) => entries.where((e) => e.info.package == package).firstOrNull,
    ),
  );
  if (entry == null) return const [];
  final items = await ref
      .read(pluginManagerProvider.notifier)
      .callLatest(entry, 1, timeout: PluginManager.backgroundTimeout);
  // 每源单独留痕：「首页少了某个扩展」要能分清是没拉到还是没渲染。
  AppLogger.i(LogTag.home, 'latest $package=${items.length}');
  return items;
}, retry: _noRetry);

/// 追更新鲜化（每会话一次）：后台静默刷新追番条目的总集数。
/// 「有更新」徽标依赖 follows.totalEpisode——此前只在播放时更新，
/// 追了不看就是死的；进首页刷一轮让徽标变活。
bool _followsRefreshScheduled = false;

/// 由首页 build 调用：每会话调度一次（postFrame，不占首帧）。
void scheduleFollowsRefresh(WidgetRef ref) {
  if (_followsRefreshScheduled) return;
  _followsRefreshScheduled = true;
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => unawaited(_refreshFollowsSilently(ref)),
  );
}

Future<void> _refreshFollowsSilently(WidgetRef ref) async {
  try {
    final follows = await ref.read(followsRepositoryProvider).list();
    if (follows.isEmpty) return;
    final entries = ref.read(pluginManagerProvider);
    var changed = false;
    // 串行刷新：同一插件实例的并发调用不做假设，且追番数量级小。
    for (final f in follows) {
      final entry = entries
          .where((e) => e.info.package == f.sourcePackage)
          .firstOrNull;
      if (entry == null) continue; // 源已卸载：跳过
      try {
        final detail = await ref
            .read(pluginManagerProvider.notifier)
            .callDetail(
              entry,
              f.bangumiUrl,
              timeout: PluginManager.backgroundTimeout,
            );
        final total = detail?.episodes.length ?? 0;
        if (total > 0 && total != f.totalEpisode) {
          await ref
              .read(followsRepositoryProvider)
              .updateTotalEpisode(f.sourcePackage, f.bangumiUrl, total);
          changed = true;
        }
      } on Object catch (e) {
        // L2：单条失败静默留痕，不影响其余条目。
        AppLogger.w(LogTag.home, 'refresh follow failed: ${f.title}', e);
      }
    }
    if (changed) ref.invalidate(followsProvider);
  } on Object catch (e) {
    AppLogger.w(LogTag.home, 'refresh follows failed', e);
  }
}
