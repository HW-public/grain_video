import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';

/// 源主页：该插件 latest 分页流（触底加载更多）。
/// riverpod 3 family notifier：参数走构造函数。
class SourceLatest extends AsyncNotifier<List<BangumiItem>> {
  SourceLatest(this._package);

  /// 以插件包名为 family key：插件重载会换新 [PluginEntry] 实例，
  /// 用实例做 key 会泄漏 provider 并丢失缓存。
  final String _package;

  PluginEntry? _entry() => ref
      .read(pluginManagerProvider)
      .where((e) => e.info.package == _package)
      .firstOrNull;
  int _page = 1;

  /// 是否可能还有下一页（上一页满员即假设有；不满即末页）。
  bool _hasMore = false;
  bool get hasMore => _hasMore;

  /// 翻页在途闸（K-09）：滚动通知每帧都会满足触底条件，必须在这里挡住
  /// 并发的 `callLatest`；页面侧只读 [loadingMore] 展示底部转圈。
  bool _loadingMore = false;
  bool get loadingMore => _loadingMore;

  @override
  Future<List<BangumiItem>> build() async {
    _page = 1;
    _loadingMore = false;
    final entry = _entry();
    if (entry == null) return const [];
    final items = await ref
        .read(pluginManagerProvider.notifier)
        .callLatest(entry, 1, timeout: PluginManager.backgroundTimeout);
    _hasMore = items.length >= 20; // 各源单页 20 条范式
    return items;
  }

  Future<void> loadMore() async {
    // 闸 + 末页判断放在同一个同步入口：滚动每帧调用时只有第一次进入。
    if (_loadingMore || !_hasMore) return;
    _loadingMore = true;
    final nextPage = _page + 1;
    final current = state.value ?? const <BangumiItem>[];
    try {
      final entry = _entry();
      if (entry == null) return;
      final next = await ref
          .read(pluginManagerProvider.notifier)
          .callLatest(entry, nextPage);
      // 只有闸内的这次请求能推进页码（并发已被闸挡住，这里防御重建竞态）。
      _page = nextPage;
      _hasMore = next.length >= 20;
      // 去重防御：重复 url 不追加。
      final seen = current.map((e) => e.url).toSet();
      state = AsyncData([
        ...current,
        ...next.where((e) => !seen.contains(e.url)),
      ]);
    } on Object catch (e, st) {
      AppLogger.w(LogTag.source, 'load more failed: $_package', e);
      // 翻页失败不能把已加载的列表整体替换成错误页：保留现有数据，
      // 下次触底会再次尝试。
      if (current.isEmpty) {
        state = AsyncError(e, st);
      } else {
        state = AsyncData(current);
      }
    } finally {
      _loadingMore = false;
    }
  }
}
