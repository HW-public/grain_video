import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/database.dart';
import '../../../data/db/repositories.dart';
import '../../../extension/models.dart';
import '../../../extension/plugin_manager.dart';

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

/// 追番记录（null = 未追）。
final followProvider = FutureProvider.autoDispose.family<Follow?, BangumiRef>((
  ref,
  bangumi,
) async {
  final repo = ref.watch(followsRepositoryProvider);
  return repo.find(bangumi.src, bangumi.url);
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

  /// 追番/取消追番切换；追番时以当前选集数作为总集数写入进度。
  Future<void> toggleFollow(BangumiRef bangumi, BangumiDetail detail) async {
    final repo = _ref.read(followsRepositoryProvider);
    final existing = await repo.find(bangumi.src, bangumi.url);
    if (existing != null) {
      await repo.remove(bangumi.src, bangumi.url);
    } else {
      await repo.insertFollow(
        sourcePackage: bangumi.src,
        bangumiUrl: bangumi.url,
        title: detail.title,
        cover: detail.cover,
        currentEpisode: 0,
        totalEpisode: detail.episodes.length,
      );
    }
    _ref.invalidate(followProvider(bangumi));
  }
}

final bangumiActionsProvider = Provider<BangumiActions>(
  (ref) => BangumiActions(ref),
);
