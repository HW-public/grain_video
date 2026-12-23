import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/data/db/favorites_repository.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/providers/bangumi_providers.dart';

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
