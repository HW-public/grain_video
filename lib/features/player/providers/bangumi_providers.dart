import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/data/db/favorites_repository.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';

/// 条目参数：插件包名（src）+ 条目 url。
/// 收藏/追番状态与动作都以它为 family key。
class BangumiRef {
  const BangumiRef({required this.src, required this.url});

  final String src;
  final String url;

  @override
  bool operator ==(Object other) =>
      other is BangumiRef && other.src == src && other.url == url;

  @override
  int get hashCode => Object.hash(src, url);
}

/// 按包名从已装载插件里找条目来源；找不到（未安装/已卸载）返回 null。
final bangumiEntryProvider = Provider.autoDispose
    .family<PluginEntry?, BangumiRef>((ref, bangumi) {
      final entries = ref.watch(pluginManagerProvider);
      for (final e in entries) {
        if (e.info.package == bangumi.src) return e;
      }
      return null;
    });

/// 收藏状态（实时反映 favorites 表）。
final favoriteProvider = FutureProvider.autoDispose.family<bool, BangumiRef>((
  ref,
  bangumi,
) async {
  final repo = ref.watch(favoritesRepositoryProvider);
  return repo.isFavorite(bangumi.src, bangumi.url);
});

/// 某条目各集观看进度（0~1，key = episodeUrl）：竖屏选集格底部进度条。
final episodeProgressProvider = FutureProvider.autoDispose
    .family<Map<String, double>, BangumiRef>((ref, bangumi) async {
      final history = await ref
          .watch(watchHistoryRepositoryProvider)
          .forBangumi(bangumi.src, bangumi.url);
      return {
        for (final h in history)
          if (h.durationMs > 0)
            h.episodeUrl: (h.positionMs >= h.durationMs - 5000)
                ? 1.0
                : (h.positionMs / h.durationMs).clamp(0.0, 1.0),
      };
    });

/// 条目动作入口：页面只调本控制器，不直接碰仓库。
class BangumiActions {
  BangumiActions(this._ref);

  final Ref _ref;

  Future<void> toggleFavorite(BangumiRef bangumi, BangumiDetail detail) async {
    final repo = _ref.read(favoritesRepositoryProvider);
    await repo.toggle(
      sourcePackage: bangumi.src,
      bangumiUrl: bangumi.url,
      title: detail.title,
      cover: detail.cover,
    );
    _ref.invalidate(favoriteProvider(bangumi));
  }
}

final bangumiActionsProvider = Provider<BangumiActions>(
  (ref) => BangumiActions(ref),
);
