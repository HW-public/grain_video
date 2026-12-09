import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_logger.dart';

import '../../../data/db/database.dart';
import '../../../data/db/repositories.dart';
import '../../../extension/models.dart';
import '../../../extension/plugin_manager.dart';

/// 最近观看历史（首页「继续观看」横滑条数据源）。
/// 常驻不自动销毁：切底部 tab 回来保持缓存，仅下拉刷新重新拉取。
/// 按已安装插件过滤：源卸载后条目播不了，不应再占 hero 位。
final recentWatchProvider = FutureProvider<List<WatchHistory>>((ref) async {
  final installed = ref.watch(installedPluginPackagesProvider);
  return ref
      .watch(watchHistoryRepositoryProvider)
      .recent(limit: 20, sourcePackages: installed);
});

/// 追番列表（首页「追更提醒」数据源）。常驻缓存，同上。
final followsProvider = FutureProvider<List<Follow>>((ref) async {
  final installed = ref.watch(installedPluginPackagesProvider);
  return ref.watch(followsRepositoryProvider).list(sourcePackages: installed);
});

/// 跨源条目：内容 + 所属插件包名（点跳详情取 src 用）。
typedef SourcedItem = ({BangumiItem item, String sourcePackage});

/// 首页合并「最近更新」：全部插件 latest 第一页并发拉取，按源轮流交错混排。
/// 单插件失败不影响其余源（该源缺席混排）；全部失败抛错由分区错误态呈现。
final mergedLatestProvider = FutureProvider<List<SourcedItem>>((ref) async {
  final entries = ref.watch(pluginManagerProvider);
  var succeeded = 0;
  Object? firstError;
  final results = await Future.wait(
    entries.map((e) async {
      try {
        final items = await ref
            .read(pluginManagerProvider.notifier)
            .callLatest(e, 1, timeout: PluginManager.backgroundTimeout);
        succeeded++;
        return (entry: e, items: items);
      } on Object catch (err) {
        // 单源失败不影响其它源，但要留痕；全部失败交给分区错误态。
        firstError ??= err;
        AppLogger.w('home', 'latest failed: ${e.info.package}', err);
        return (entry: e, items: const <BangumiItem>[]);
      }
    }),
  );
  if (entries.isNotEmpty && succeeded == 0) {
    throw firstError ?? StateError('all sources failed');
  }
  // 按源轮流交错（源 A1 B1 C1 A2 B2 C2…），避免头部被单一源占满。
  final maxLen = results.fold(
    0,
    (m, r) => r.items.length > m ? r.items.length : m,
  );
  final merged = <SourcedItem>[];
  for (var i = 0; i < maxLen; i++) {
    for (final r in results) {
      if (i < r.items.length) {
        merged.add((item: r.items[i], sourcePackage: r.entry.info.package));
      }
    }
  }
  return merged;
});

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
        AppLogger.w('home', 'refresh follow failed: ${f.title}', e);
      }
    }
    if (changed) ref.invalidate(followsProvider);
  } on Object catch (e) {
    AppLogger.w('home', 'refresh follows failed', e);
  }
}
