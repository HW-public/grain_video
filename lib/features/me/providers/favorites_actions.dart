import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/favorites_repository.dart';
import 'package:grain_video/features/me/providers/me_providers.dart';

/// 收藏列表的写操作入口：页面只依赖本 provider，不直接接触仓库。
class FavoritesActions {
  FavoritesActions(this._ref);

  final Ref _ref;

  /// 显式取消收藏并刷新列表。
  Future<void> remove(Favorite item) async {
    await _ref
        .read(favoritesRepositoryProvider)
        .removeFavorite(
          sourcePackage: item.sourcePackage,
          bangumiUrl: item.bangumiUrl,
        );
    _ref.invalidate(favoritesListProvider);
  }

  /// 批量取消收藏（编辑多选删除）。
  Future<void> removeAll(Iterable<Favorite> items) async {
    for (final item in items) {
      await remove(item);
    }
  }
}

final favoritesActionsProvider = Provider<FavoritesActions>(
  (ref) => FavoritesActions(ref),
);
