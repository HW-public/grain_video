import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';

/// 收藏仓库。
class FavoritesRepository {
  FavoritesRepository(this._db);

  final AppDatabase _db;

  Future<bool> isFavorite(String sourcePackage, String bangumiUrl) async {
    final row =
        await (_db.select(_db.favorites)..where(
              (t) =>
                  t.sourcePackage.equals(sourcePackage) &
                  t.bangumiUrl.equals(bangumiUrl),
            ))
            .getSingleOrNull();
    return row != null;
  }

  /// 收藏表变更通知（收藏/取消收藏/删除都会触发）。
  Stream<void> watchUpdates() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.favorites)).map((_) {});

  /// 切换收藏状态，返回切换后的状态（true=已收藏）。
  ///
  /// 读改写放进同一事务：drift 单连接下事务串行化，连点两次不会双插
  /// 撞 UNIQUE；写入再叠一层 `DoNothing` 兜底（唯一键冲突即视为已收藏）。
  Future<bool> toggle({
    required String sourcePackage,
    required String bangumiUrl,
    required String title,
    String cover = '',
  }) {
    return _db.transaction(() async {
      final existing =
          await (_db.select(_db.favorites)..where(
                (t) =>
                    t.sourcePackage.equals(sourcePackage) &
                    t.bangumiUrl.equals(bangumiUrl),
              ))
              .getSingleOrNull();
      if (existing != null) {
        await (_db.delete(_db.favorites)..where(
              (t) =>
                  t.sourcePackage.equals(sourcePackage) &
                  t.bangumiUrl.equals(bangumiUrl),
            ))
            .go();
        return false;
      }
      await _db
          .into(_db.favorites)
          .insert(
            FavoritesCompanion.insert(
              sourcePackage: sourcePackage,
              bangumiUrl: bangumiUrl,
              title: title,
              createdAt: DateTime.now(),
              cover: Value(cover),
            ),
            onConflict: DoNothing(
              target: [_db.favorites.sourcePackage, _db.favorites.bangumiUrl],
            ),
          );
      return true;
    });
  }

  /// 显式取消收藏（不存在时为空操作）。
  ///
  /// 批量删除/按钮取消必须用它，不要复用 [toggle]：列表未刷新时
  /// toggle 读到 false 会「删除变收藏」。
  Future<void> removeFavorite({
    required String sourcePackage,
    required String bangumiUrl,
  }) {
    return (_db.delete(_db.favorites)..where(
          (t) =>
              t.sourcePackage.equals(sourcePackage) &
              t.bangumiUrl.equals(bangumiUrl),
        ))
        .go();
  }

  /// 收藏列表（按收藏时间倒序）；[sourcePackages] 语义同
  /// 与 `WatchHistoryRepository.recent` 一致。
  Future<List<Favorite>> list({Set<String>? sourcePackages}) {
    if (sourcePackages != null && sourcePackages.isEmpty) {
      return Future.value(const []);
    }
    final query = _db.select(_db.favorites)
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]);
    if (sourcePackages != null) {
      query.where((t) => t.sourcePackage.isIn(sourcePackages));
    }
    return query.get();
  }
}

final favoritesRepositoryProvider = Provider<FavoritesRepository>(
  (ref) => FavoritesRepository(ref.watch(databaseProvider)),
);
