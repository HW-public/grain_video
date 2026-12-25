import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/cache/app_image_cache.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';
import 'package:grain_video/data/db/refresh_on_table_updates.dart';
import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/data/db/favorites_repository.dart';
import 'package:grain_video/data/db/follows_repository.dart';
import 'package:grain_video/extension/plugin_manager.dart';

/// 「我的-观看历史」列表：AsyncNotifier 保持三态语义。
///
/// 左滑删除走乐观移除（先同步从 state 去掉满足 Dismissible
/// 「onDismissed 后须同步出树」的断言，再后台落库）。
///
/// 列表按已安装插件过滤：源卸载后条目无法播放，隐藏优于点开报错；
/// watch installedPluginPackagesProvider 让装卸插件即时刷新列表。
class WatchHistoryListNotifier extends AsyncNotifier<List<WatchHistory>> {
  @override
  Future<List<WatchHistory>> build() {
    final installed = ref.watch(installedPluginPackagesProvider);
    final repo = ref.watch(watchHistoryRepositoryProvider);
    refreshOnTableUpdates(ref, repo.watchUpdates());
    return repo.recent(sourcePackages: installed);
  }

  /// 乐观删除：UI 立即移除，数据库后台落盘。
  Future<void> remove(int id) async {
    final current = state.value ?? const <WatchHistory>[];
    state = AsyncData(current.where((e) => e.id != id).toList());
    await ref.read(watchHistoryRepositoryProvider).remove(id);
  }

  /// 重新加载（错误重试）。
  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref
          .read(watchHistoryRepositoryProvider)
          .recent(sourcePackages: ref.read(installedPluginPackagesProvider)),
    );
  }

  /// 清空全部历史（确认对话框后调用）。
  Future<void> clearAll() async {
    await ref.read(watchHistoryRepositoryProvider).clear();
    state = const AsyncData(<WatchHistory>[]);
  }
}

final watchHistoryListProvider =
    AsyncNotifierProvider<WatchHistoryListNotifier, List<WatchHistory>>(
      WatchHistoryListNotifier.new,
    );

final favoritesListProvider = FutureProvider<List<Favorite>>((ref) {
  final installed = ref.watch(installedPluginPackagesProvider);
  final repo = ref.watch(favoritesRepositoryProvider);
  refreshOnTableUpdates(ref, repo.watchUpdates());
  return repo.list(sourcePackages: installed);
});

/// 收藏卡片关联的追番进度（看到 N/M 集 / 已完结徽标与筛选），随追番表写入刷新。
final favoritesFollowsProvider = FutureProvider<List<Follow>>((ref) {
  final installed = ref.watch(installedPluginPackagesProvider);
  final repo = ref.watch(followsRepositoryProvider);
  refreshOnTableUpdates(ref, repo.watchUpdates());
  return repo.list(sourcePackages: installed);
});

/// 图片缓存磁盘占用（字节），缓存清理页与「我的」行共用。
final imageCacheSizeProvider = FutureProvider<int>((ref) {
  return AppImageCache.sizeBytes();
});

/// 安装包缓存占用（字节），缓存清理页展示/清理。
final apkCacheSizeProvider = FutureProvider<int>((ref) {
  return AppUpdater.apkCacheBytes();
});

/// 运行日志落盘占用（字节）。
final logCacheSizeProvider = FutureProvider<int>((ref) {
  return AppLogger.sizeBytes();
});

/// 安装包与临时目录残留（不含图片缓存，字节）。
final tempCacheSizeProvider = FutureProvider<int>((ref) {
  return AppUpdater.tempCacheBytes();
});

/// 观看历史与断点进度占用（字节），随历史表写入/清理自动重算。
final historyCacheSizeProvider = FutureProvider<int>((ref) {
  final repo = ref.watch(watchHistoryRepositoryProvider);
  refreshOnTableUpdates(ref, repo.watchUpdates());
  return repo.sizeBytes();
});

final downloadBytesProvider = FutureProvider<int>((ref) async {
  final db = ref.watch(databaseProvider);
  final rows = await db.select(db.downloads).get();
  return rows.fold<int>(0, (sum, d) => sum + d.receivedBytes);
});
