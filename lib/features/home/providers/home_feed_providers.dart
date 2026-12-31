import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/home/providers/home_feed_item.dart';
import 'package:grain_video/features/home/providers/home_feed_view.dart';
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

/// 首页链路一律不自动重试：失败由逐源跳过或页面错误态 + 手动重试处理。
/// riverpod 3 默认对失败 FutureProvider 指数退避重试 10 次（200ms→6.4s），
/// 每次重试都会让当前源重载，慢源/坏源会把网格拖在骨架屏。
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
      AppLogger.i(
        LogTag.home,
        'category ${arg.category} ${arg.package}=${items.length}',
      );
      return items;
    }, retry: _noRetry);

/// 首页每次展示的批大小：首屏一批、每次触底各一批。
const int kHomeFeedBatchSize = 10;

/// 首页顺序分批流（指定分类 Tab）：推荐 = 各源 `latest` 第一页；电影 / 综艺 =
/// 各支持源 `category` 第一页。严格按源顺序加载——首个源的第 1 页取回后先吐
/// [kHomeFeedBatchSize] 条，其余留在内存缓存；触底先吐缓存，当前源吃尽才拉
/// 下一个源的第 1 页。首屏只发一个源的请求，不再并发拉齐所有源互相等。
///
/// 单源失败或返回空列表：自动跳过换下一个；所有源都没有内容时，若曾发生错误
/// 抛首个错误（页面错误态 + 重试），否则展示空态。
final homeFeedProvider =
    AsyncNotifierProvider.family<HomeFeedNotifier, HomeFeedView, HomeTab>(
      (tab) => HomeFeedNotifier(tab),
      retry: _noRetry,
    );

class HomeFeedNotifier extends AsyncNotifier<HomeFeedView> {
  HomeFeedNotifier(this.tab);

  final HomeTab tab;

  List<String> _packages = const [];
  int _nextSource = 0;
  String? _currentPackage;
  List<BangumiItem> _buffer = const [];
  int _bufferPos = 0;
  Object? _firstError;
  int _generation = 0;
  Future<void> _chain = Future<void>.value();

  @override
  Future<HomeFeedView> build() async {
    // 只关心源包名列表与分类支持变化（如扩展装卸/更新），其它状态不动首页流。
    ref.watch(
      pluginManagerProvider.select(
        (entries) => entries.map((e) => e.info.package).join(','),
      ),
    );
    final manager = ref.read(pluginManagerProvider.notifier);
    final category = tab.category;
    _packages = [
      for (final e in ref.read(pluginManagerProvider))
        if (category == null || manager.supportsCategory(e)) e.info.package,
    ];
    _nextSource = 0;
    _currentPackage = null;
    _buffer = const [];
    _bufferPos = 0;
    _firstError = null;
    _chain = Future<void>.value();
    final gen = ++_generation;

    final view = await _fillUntilBatch(const [], gen);
    if (view.items.isEmpty && _firstError != null) throw _firstError!;
    return view;
  }

  bool get _hasBuffered =>
      _currentPackage != null && _bufferPos < _buffer.length;

  bool get _hasMoreLeft => _hasBuffered || _nextSource < _packages.length;

  /// 追加下一批（最多 [kHomeFeedBatchSize] 条）。串行执行，重复触底幂等。
  Future<void> loadMore() {
    final gen = _generation;
    _chain = _chain.then((_) => _appendMore(gen), onError: (_) {});
    return _chain;
  }

  Future<void> _appendMore(int gen) async {
    final current = state.asData?.value;
    if (gen != _generation ||
        current == null ||
        !current.hasMore ||
        current.loadingMore) {
      return;
    }
    state = AsyncData(
      HomeFeedView(
        items: current.items,
        hasMore: current.hasMore,
        loadingMore: true,
      ),
    );
    final view = await _fillUntilBatch(current.items, gen);
    if (gen != _generation) return;
    state = AsyncData(view);
  }

  /// 循环「吐当前源缓存 → 缓存空了就拉下一个源的第 1 页」，直到本次新增满一批
  /// 或所有源吃尽。返回累计 [items] 的新状态。
  Future<HomeFeedView> _fillUntilBatch(
    List<HomeFeedItem> items,
    int gen,
  ) async {
    final start = items.length;
    final out = List<HomeFeedItem>.of(items);
    while (out.length - start < kHomeFeedBatchSize) {
      if (_hasBuffered) {
        final pkg = _currentPackage!;
        final want = kHomeFeedBatchSize - (out.length - start);
        final end = _bufferPos + want < _buffer.length
            ? _bufferPos + want
            : _buffer.length;
        for (var i = _bufferPos; i < end; i++) {
          out.add(HomeFeedItem(item: _buffer[i], package: pkg));
        }
        _bufferPos = end;
        continue;
      }
      if (_nextSource >= _packages.length) break;
      final pkg = _packages[_nextSource++];
      final ok = await _loadSourceFirstPage(pkg, gen);
      if (gen != _generation) {
        return HomeFeedView(items: out, hasMore: false, loadingMore: false);
      }
      if (ok) {
        _currentPackage = pkg;
        _bufferPos = 0;
      }
    }
    return HomeFeedView(items: out, hasMore: _hasMoreLeft, loadingMore: false);
  }

  /// 拉指定源第 1 页进缓存；失败或空表返回 false（由调用方继续下一个源）。
  Future<bool> _loadSourceFirstPage(String pkg, int gen) async {
    final category = tab.category;
    try {
      final items = category == null
          ? await ref.read(pluginLatestProvider(pkg).future)
          : await ref.read(
              pluginCategoryProvider((package: pkg, category: category)).future,
            );
      if (gen != _generation) return false;
      if (items.isEmpty) {
        AppLogger.i(LogTag.home, 'feed source empty, skip: $pkg');
        return false;
      }
      _buffer = items;
      _bufferPos = 0;
      _currentPackage = pkg;
      return true;
    } on Object catch (e) {
      if (gen != _generation) return false;
      _firstError ??= e;
      AppLogger.w(LogTag.home, 'feed source failed, skip: $pkg', e);
      return false;
    }
  }
}

void _invalidateFeedSources(WidgetRef ref, HomeTab tab) {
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
}

/// 首页下拉刷新：清掉该 Tab 各源第 1 页缓存，并从第一个源重新顺序加载。
Future<void> refreshHomeFeed(WidgetRef ref, HomeTab tab) async {
  _invalidateFeedSources(ref, tab);
  ref.invalidate(homeFeedProvider(tab));
  await ref.read(homeFeedProvider(tab).future);
}

/// 错误态重试：与下拉刷新同源处理（清叶子缓存 + 重置顺序流）。
void retryHomeFeed(WidgetRef ref, HomeTab tab) {
  _invalidateFeedSources(ref, tab);
  ref.invalidate(homeFeedProvider(tab));
}
