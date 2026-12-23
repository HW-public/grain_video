import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';

/// 观看历史仓库。
class WatchHistoryRepository {
  WatchHistoryRepository(this._db);

  final AppDatabase _db;

  /// 记录/更新一集的播放进度（同 (sourcePackage, episodeUrl) 覆盖）。
  ///
  /// 用唯一键 upsert 而非 delete+insert：自增 id 保持不变，
  /// 列表 item 的左滑删除/hero 动画不会因 5s 落库而指向失效 id。
  /// 注意 drift 的 `insertOnConflictUpdate` 默认只认主键，
  /// 这里必须显式把唯一键列作为 conflict target。
  Future<void> saveProgress({
    required String sourcePackage,
    required String bangumiUrl,
    required String title,
    required String episodeUrl,
    String cover = '',
    String episodeTitle = '',
    int positionMs = 0,
    int durationMs = 0,
  }) async {
    final row = WatchHistoriesCompanion.insert(
      sourcePackage: sourcePackage,
      bangumiUrl: bangumiUrl,
      title: title,
      episodeUrl: episodeUrl,
      updatedAt: DateTime.now(),
      cover: Value(cover),
      episodeTitle: Value(episodeTitle),
      positionMs: Value(positionMs),
      durationMs: Value(durationMs),
    );
    await _db
        .into(_db.watchHistories)
        .insert(
          row,
          onConflict: DoUpdate(
            (_) => row,
            target: [
              _db.watchHistories.sourcePackage,
              _db.watchHistories.episodeUrl,
            ],
          ),
        );
  }

  /// 最近观看（按更新时间倒序）。
  ///
  /// [sourcePackages] 非空集合时按来源插件过滤（已卸载源的条目不展示，
  /// 见 installedPluginPackagesProvider）；空集合直接返回空——全部源
  /// 都卸载了，没有什么可播的。
  Future<List<WatchHistory>> recent({
    int limit = 50,
    Set<String>? sourcePackages,
  }) {
    if (sourcePackages != null && sourcePackages.isEmpty) {
      return Future.value(const []);
    }
    final query = _db.select(_db.watchHistories)
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
      ..limit(limit);
    if (sourcePackages != null) {
      query.where((t) => t.sourcePackage.isIn(sourcePackages));
    }
    return query.get();
  }

  /// 删除单条观看历史（左滑删除）。
  Future<void> remove(int id) async {
    await (_db.delete(_db.watchHistories)..where((t) => t.id.equals(id))).go();
  }

  /// 某条目的全部观看记录（续播/选集用）。
  Future<List<WatchHistory>> forBangumi(
    String sourcePackage,
    String bangumiUrl,
  ) {
    return (_db.select(_db.watchHistories)
          ..where(
            (t) =>
                t.sourcePackage.equals(sourcePackage) &
                t.bangumiUrl.equals(bangumiUrl),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
        .get();
  }

  /// 清空全部观看历史。
  Future<void> clear() => _db.delete(_db.watchHistories).go();

  /// 历史表变更通知（进度落库、删除、清空都会触发）。
  Stream<void> watchUpdates() => _db
      .tableUpdates(TableUpdateQuery.onTable(_db.watchHistories))
      .map((_) {});

  /// 历史记录估算占用字节：6 个文本列 UTF-8 长度 + 4 个 8 字节数值/时间列。
  Future<int> sizeBytes() async {
    final rows = await _db.select(_db.watchHistories).get();
    var total = 0;
    for (final r in rows) {
      total +=
          32 +
          utf8.encode(r.sourcePackage).length +
          utf8.encode(r.bangumiUrl).length +
          utf8.encode(r.title).length +
          utf8.encode(r.cover).length +
          utf8.encode(r.episodeUrl).length +
          utf8.encode(r.episodeTitle).length;
    }
    return total;
  }
}

final watchHistoryRepositoryProvider = Provider<WatchHistoryRepository>(
  (ref) => WatchHistoryRepository(ref.watch(databaseProvider)),
);
