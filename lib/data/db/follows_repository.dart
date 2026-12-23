import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';

/// 追番进度仓库。
class FollowsRepository {
  FollowsRepository(this._db);

  final AppDatabase _db;

  /// 仅更新已知总集数（追更新鲜化用，不动观看进度）。
  Future<void> updateTotalEpisode(
    String sourcePackage,
    String bangumiUrl,
    int totalEpisode,
  ) {
    return (_db.update(_db.follows)..where(
          (t) =>
              t.sourcePackage.equals(sourcePackage) &
              t.bangumiUrl.equals(bangumiUrl),
        ))
        .write(FollowsCompanion(totalEpisode: Value(totalEpisode)));
  }

  /// 写入/更新追番进度。
  ///
  /// 单条 UPDATE，影响 0 行即「未追，不处理」：5s 落库的更新不会把
  /// 刚被移除的追番重新插回来（旧实现 delete+insert 会「复活」）。
  /// 新建追番请用 [insertFollow]。返回是否命中已追条目。
  Future<bool> setProgress({
    required String sourcePackage,
    required String bangumiUrl,
    int currentEpisode = 0,
    int totalEpisode = 0,
  }) async {
    final affected =
        await (_db.update(_db.follows)..where(
              (t) =>
                  t.sourcePackage.equals(sourcePackage) &
                  t.bangumiUrl.equals(bangumiUrl),
            ))
            .write(
              FollowsCompanion(
                currentEpisode: Value(currentEpisode),
                totalEpisode: Value(totalEpisode),
                updatedAt: Value(DateTime.now()),
              ),
            );
    return affected > 0;
  }

  /// 新建追番记录（已存在则不改，避免并发双击覆盖已有进度）。
  Future<void> insertFollow({
    required String sourcePackage,
    required String bangumiUrl,
    required String title,
    String cover = '',
    int currentEpisode = 0,
    int totalEpisode = 0,
  }) async {
    await _db
        .into(_db.follows)
        .insert(
          FollowsCompanion.insert(
            sourcePackage: sourcePackage,
            bangumiUrl: bangumiUrl,
            title: title,
            updatedAt: DateTime.now(),
            cover: Value(cover),
            currentEpisode: Value(currentEpisode),
            totalEpisode: Value(totalEpisode),
          ),
          onConflict: DoNothing(
            target: [_db.follows.sourcePackage, _db.follows.bangumiUrl],
          ),
        );
  }

  Future<Follow?> find(String sourcePackage, String bangumiUrl) {
    return (_db.select(_db.follows)..where(
          (t) =>
              t.sourcePackage.equals(sourcePackage) &
              t.bangumiUrl.equals(bangumiUrl),
        ))
        .getSingleOrNull();
  }

  /// 追番列表（按更新时间倒序）；[sourcePackages] 语义同
  /// 与 `WatchHistoryRepository.recent` 一致。
  Future<List<Follow>> list({Set<String>? sourcePackages}) {
    if (sourcePackages != null && sourcePackages.isEmpty) {
      return Future.value(const []);
    }
    final query = _db.select(_db.follows)
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    if (sourcePackages != null) {
      query.where((t) => t.sourcePackage.isIn(sourcePackages));
    }
    return query.get();
  }

  Future<void> remove(String sourcePackage, String bangumiUrl) async {
    await (_db.delete(_db.follows)..where(
          (t) =>
              t.sourcePackage.equals(sourcePackage) &
              t.bangumiUrl.equals(bangumiUrl),
        ))
        .go();
  }

  /// 追番表写入/删除时发出空事件（供列表 provider 自动刷新）。
  Stream<void> watchUpdates() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.follows)).map((_) {});
}

final followsRepositoryProvider = Provider<FollowsRepository>(
  (ref) => FollowsRepository(ref.watch(databaseProvider)),
);
