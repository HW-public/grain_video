import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';

/// 判断一条历史是否对应当前选集。URL 最可靠；跨线路时用集序号，
/// 旧数据没有序号才退回当前列表中唯一的标题或两边一致的明确集号。
/// 集号比较两侧标题的解析结果，不默认「集号 == 下标 + 1」，避免列表含
/// 预告/第 0 集等偏移项时把相邻集误并到同一行。
bool episodeHistoryMatches(
  WatchHistory h, {
  required String episodeUrl,
  required int episodeIndex,
  required String episodeTitle,
  required bool episodeTitleUnique,
}) {
  if (h.episodeUrl == episodeUrl) return true;
  if (episodeIndex < 0) return false;
  if (h.episodeIndex == episodeIndex) return true;
  if (h.episodeIndex >= 0) return false;
  final legacyNumber = legacyHistoryEpisodeNumber(h.episodeTitle);
  return (episodeTitleUnique &&
          episodeTitle.isNotEmpty &&
          h.episodeTitle == episodeTitle) ||
      (legacyNumber != null &&
          legacyNumber > 0 &&
          legacyNumber == legacyHistoryEpisodeNumber(episodeTitle));
}

/// 当前选集对应的最新一条历史；没有可确认记录时返回 null。
WatchHistory? latestHistoryForEpisode(
  Iterable<WatchHistory> history, {
  required String episodeUrl,
  required int episodeIndex,
  required String episodeTitle,
  required bool episodeTitleUnique,
}) {
  WatchHistory? latest;
  for (final h in history) {
    if (!episodeHistoryMatches(
      h,
      episodeUrl: episodeUrl,
      episodeIndex: episodeIndex,
      episodeTitle: episodeTitle,
      episodeTitleUnique: episodeTitleUnique,
    )) {
      continue;
    }
    if (latest == null || h.updatedAt.isAfter(latest.updatedAt)) latest = h;
  }
  return latest;
}

/// 观看历史仓库。
class WatchHistoryRepository {
  WatchHistoryRepository(this._db);

  final AppDatabase _db;

  /// 记录/更新一集的播放进度。
  ///
  /// 同一部番的同一集在不同线路下播放 URL 不同，因此优先用
  /// [episodeIndex] 定位；旧记录没有序号时退回集标题/URL。
  /// 合并后保留最新行的自增 id，列表左滑删除不会因 5s 落库而失效。
  Future<void> saveProgress({
    required String sourcePackage,
    required String bangumiUrl,
    required String title,
    required String episodeUrl,
    String cover = '',
    String episodeTitle = '',
    int episodeIndex = -1,
    bool episodeTitleUnique = false,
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
      episodeIndex: Value(episodeIndex),
      positionMs: Value(positionMs),
      durationMs: Value(durationMs),
    );
    await _db.transaction(() async {
      final query = _db.select(_db.watchHistories)
        ..where(
          (t) =>
              t.sourcePackage.equals(sourcePackage) &
              t.bangumiUrl.equals(bangumiUrl),
        );
      final sameBangumi = await query.get();
      final matches = sameBangumi
          .where(
            (h) => episodeHistoryMatches(
              h,
              episodeUrl: episodeUrl,
              episodeIndex: episodeIndex,
              episodeTitle: episodeTitle,
              episodeTitleUnique: episodeTitleUnique,
            ),
          )
          .toList();
      final byUrl = sameBangumi
          .where((h) => h.episodeUrl == episodeUrl)
          .toList();
      final candidates = <int>{
        for (final h in [...matches, ...byUrl]) h.id,
      };
      if (candidates.isEmpty) {
        await _db.into(_db.watchHistories).insert(row);
        return;
      }
      final rows = sameBangumi.where((h) => candidates.contains(h.id)).toList();
      rows.sort((a, b) {
        final byTime = a.updatedAt.compareTo(b.updatedAt);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
      final keep = rows.last;
      for (final h in rows) {
        if (h.id != keep.id) {
          await (_db.delete(
            _db.watchHistories,
          )..where((t) => t.id.equals(h.id))).go();
        }
      }
      await (_db.update(
        _db.watchHistories,
      )..where((t) => t.id.equals(keep.id))).write(row);
    });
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
