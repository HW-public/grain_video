import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/home/providers/home_feed_item.dart';
import 'package:grain_video/features/home/providers/home_providers.dart';
import 'package:grain_video/features/home/providers/home_tab.dart';

/// 首页当前选中的分类 Tab（推荐 / 电影 / 综艺），默认推荐。
final homeTabProvider = NotifierProvider<_HomeTabHolder, HomeTab>(
  _HomeTabHolder.new,
);

class _HomeTabHolder extends Notifier<HomeTab> {
  @override
  HomeTab build() => HomeTab.recommend;

  void select(HomeTab tab) => state = tab;
}

/// 首页聚合链路一律不自动重试：失败由聚合层单源跳过或页面错误态 + 手动重试
/// 处理。riverpod 3 默认对失败 FutureProvider 指数退避重试 10 次（200ms→6.4s），
/// 每次重试都会让聚合流重载回 loading，慢源/坏源会把整块网格拖在骨架屏。
Duration? _noRetry(int retryCount, Object error) => null;

/// 单个源的分类第一页（电影 / 综艺）：与 [pluginLatestProvider] 同构——
/// 按扩展独立加载、常驻缓存。未安装的源与不支持分类导出的源直接返回空表。
final pluginCategoryProvider =
    FutureProvider.family<
      List<BangumiItem>,
      ({String package, String category})
    >((ref, arg) async {
      final entry = ref.watch(
        pluginManagerProvider.select(
          (entries) =>
              entries.where((e) => e.info.package == arg.package).firstOrNull,
        ),
      );
      if (entry == null) return const [];
      final manager = ref.read(pluginManagerProvider.notifier);
      if (!manager.supportsCategory(entry)) return const [];
      final items = await manager.callCategory(
        entry,
        arg.category,
        1,
        timeout: PluginManager.backgroundTimeout,
      );
      // 每源单独留痕：分类少了某个扩展要能分清是没拉到还是没渲染。
      AppLogger.i(
        LogTag.home,
        'category ${arg.category} ${arg.package}=${items.length}',
      );
      return items;
    }, retry: _noRetry);

/// 首页聚合流（指定分类 Tab）：推荐 = 各源 latest 第一页；电影 / 综艺 =
/// 各支持源 category 第一页。多源按轮询交错合并（各源靠前条目先铺开，
/// 避免单一源占满首屏）。
///
/// 单源失败跳过并留痕，不影响其它源；有支持源且全部失败时抛出首个错误，
/// 由页面呈现错误态 + 重试。无支持该分类的源时返回空表（空态）。
final homeFeedProvider = FutureProvider.family<List<HomeFeedItem>, HomeTab>((
  ref,
  tab,
) async {
  final entries = ref.watch(pluginManagerProvider);
  final category = tab.category;

  final sources = <PluginEntry>[];
  final futures = <Future<List<BangumiItem>>>[];
  if (category == null) {
    for (final e in entries) {
      sources.add(e);
      futures.add(ref.watch(pluginLatestProvider(e.info.package).future));
    }
  } else {
    final manager = ref.read(pluginManagerProvider.notifier);
    for (final e in entries) {
      if (!manager.supportsCategory(e)) continue;
      sources.add(e);
      futures.add(
        ref.watch(
          pluginCategoryProvider((
            package: e.info.package,
            category: category,
          )).future,
        ),
      );
    }
  }
  if (sources.isEmpty) return const [];

  final results = await Future.wait([
    for (var i = 0; i < sources.length; i++)
      _probe(sources[i].info.package, futures[i]),
  ]);
  final firstError = results
      .where((r) => r.error != null)
      .map((r) => r.error)
      .firstOrNull;
  if (firstError != null && results.every((r) => r.error != null)) {
    throw firstError;
  }
  return _interleave(results);
}, retry: _noRetry);

class _SourceResult {
  _SourceResult(this.package, this.items) : error = null;

  _SourceResult.failed(this.package, this.error) : items = const [];

  final String package;
  final List<BangumiItem> items;
  final Object? error;
}

Future<_SourceResult> _probe(
  String package,
  Future<List<BangumiItem>> future,
) async {
  try {
    return _SourceResult(package, await future);
  } on Object catch (e) {
    AppLogger.w(LogTag.home, 'feed source failed: $package', e);
    return _SourceResult.failed(package, e);
  }
}

List<HomeFeedItem> _interleave(List<_SourceResult> results) {
  final maxLen = results.fold<int>(
    0,
    (m, r) => r.items.length > m ? r.items.length : m,
  );
  return [
    for (var i = 0; i < maxLen; i++)
      for (final r in results)
        if (i < r.items.length)
          HomeFeedItem(item: r.items[i], package: r.package),
  ];
}

Future<void> _ignoreError(Future<Object?> f) =>
    f.then((_) {}, onError: (Object _) {});

/// 拉取指定分类下各源的叶子数据（首页下拉刷新用；单源失败由聚合层兜住）。
Future<void> refreshHomeFeed(WidgetRef ref, HomeTab tab) async {
  final category = tab.category;
  final manager = ref.read(pluginManagerProvider.notifier);
  final futures = <Future<void>>[];
  for (final e in ref.read(pluginManagerProvider)) {
    if (category == null) {
      futures.add(
        _ignoreError(ref.refresh(pluginLatestProvider(e.info.package).future)),
      );
    } else if (manager.supportsCategory(e)) {
      futures.add(
        _ignoreError(
          ref.refresh(
            pluginCategoryProvider((
              package: e.info.package,
              category: category,
            )).future,
          ),
        ),
      );
    }
  }
  await Future.wait(futures);
}

/// 错误态重试：失效指定分类下各源叶子缓存与聚合结果。
/// 叶子 provider 非 autoDispose，只失效聚合不会让已失败的源重新请求。
void retryHomeFeed(WidgetRef ref, HomeTab tab) {
  final category = tab.category;
  final manager = ref.read(pluginManagerProvider.notifier);
  for (final e in ref.read(pluginManagerProvider)) {
    if (category == null) {
      ref.invalidate(pluginLatestProvider(e.info.package));
    } else if (manager.supportsCategory(e)) {
      ref.invalidate(
        pluginCategoryProvider((package: e.info.package, category: category)),
      );
    }
  }
  ref.invalidate(homeFeedProvider(tab));
}
