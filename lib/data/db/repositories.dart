import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/core/constants/download_status.dart';

/// 数据库单例（随 ProviderContainer 生命周期关闭）。
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

/// 表写入/删除时自动失效当前 provider：播放器在 player feature 内写库，
/// 不能跨 feature 反向 invalidate「我的」provider，改由数据层广播变更。
void refreshOnTableUpdates(Ref ref, Stream<void> updates) {
  var disposed = false;
  final sub = updates.listen((_) {
    if (!disposed) ref.invalidateSelf();
  });
  ref.onDispose(() {
    disposed = true;
    sub.cancel();
  });
}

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

/// 搜索历史仓库：keyword 去重置顶，最多保留 [recent] 的 limit 条。
class SearchHistoryRepository {
  SearchHistoryRepository(this._db);

  final AppDatabase _db;

  /// 最近搜索（按时间倒序；毫秒并列时按插入序倒序兜底）。
  Future<List<String>> recent({int limit = 20}) async {
    final rows =
        await (_db.select(_db.searchHistories)
              ..orderBy([
                (t) => OrderingTerm.desc(t.searchedAt),
                (t) => OrderingTerm.desc(t.id),
              ])
              ..limit(limit))
            .get();
    return [for (final r in rows) r.keyword];
  }

  /// 记录一次搜索（已存在则删旧插新：时间戳与自增 id 都刷新，双关键字排序都置顶）。
  Future<void> add(String keyword) async {
    final k = keyword.trim();
    if (k.isEmpty) return;
    await _db.transaction(() async {
      await (_db.delete(
        _db.searchHistories,
      )..where((t) => t.keyword.equals(k))).go();
      await _db
          .into(_db.searchHistories)
          .insert(
            SearchHistoriesCompanion.insert(
              keyword: k,
              searchedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
    });
  }

  /// 删除单条搜索历史。
  Future<void> remove(String keyword) async {
    await (_db.delete(
      _db.searchHistories,
    )..where((t) => t.keyword.equals(keyword))).go();
  }

  Future<void> clear() => _db.delete(_db.searchHistories).go();
}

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
  /// [WatchHistoryRepository.recent]。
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
  /// [WatchHistoryRepository.recent]。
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
}

final watchHistoryRepositoryProvider = Provider<WatchHistoryRepository>(
  (ref) => WatchHistoryRepository(ref.watch(databaseProvider)),
);

final favoritesRepositoryProvider = Provider<FavoritesRepository>(
  (ref) => FavoritesRepository(ref.watch(databaseProvider)),
);

final followsRepositoryProvider = Provider<FollowsRepository>(
  (ref) => FollowsRepository(ref.watch(databaseProvider)),
);

final searchHistoryRepositoryProvider = Provider<SearchHistoryRepository>(
  (ref) => SearchHistoryRepository(ref.watch(databaseProvider)),
);

/// 下载任务仓库。
class DownloadsRepository {
  DownloadsRepository(this._db);

  final AppDatabase _db;

  Future<Download?> findByEpisode(String sourcePackage, String episodeUrl) {
    return (_db.select(_db.downloads)..where(
          (t) =>
              t.sourcePackage.equals(sourcePackage) &
              t.episodeUrl.equals(episodeUrl),
        ))
        .getSingleOrNull();
  }

  Future<Download> insert({
    required String sourcePackage,
    required String bangumiUrl,
    required String episodeUrl,
    required String title,
    String cover = '',
    String episodeTitle = '',
    String streamUrl = '',
    String headersJson = '',
  }) async {
    final existing = await findByEpisode(sourcePackage, episodeUrl);
    if (existing != null) return existing;
    final id = await _db
        .into(_db.downloads)
        .insert(
          DownloadsCompanion.insert(
            sourcePackage: sourcePackage,
            bangumiUrl: bangumiUrl,
            episodeUrl: episodeUrl,
            title: title,
            createdAt: DateTime.now(),
            cover: Value(cover),
            episodeTitle: Value(episodeTitle),
            streamUrl: Value(streamUrl),
            headersJson: Value(headersJson),
          ),
        );
    return (await (_db.select(
      _db.downloads,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  Future<List<Download>> list() {
    return (_db.select(
      _db.downloads,
    )..orderBy([(t) => OrderingTerm.desc(t.createdAt)])).get();
  }

  Future<void> updateStatus(int id, DownloadStatus status, {String? errorMsg}) {
    return (_db.update(_db.downloads)..where((t) => t.id.equals(id))).write(
      DownloadsCompanion(
        status: Value(status.name),
        errorMsg: errorMsg == null ? const Value.absent() : Value(errorMsg),
      ),
    );
  }

  Future<void> updateProgress({
    required int id,
    int? receivedBytes,
    int? totalBytes,
    int? doneSegments,
    int? totalSegments,
  }) {
    return (_db.update(_db.downloads)..where((t) => t.id.equals(id))).write(
      DownloadsCompanion(
        receivedBytes: receivedBytes == null
            ? const Value.absent()
            : Value(receivedBytes),
        totalBytes: totalBytes == null
            ? const Value.absent()
            : Value(totalBytes),
        doneSegments: doneSegments == null
            ? const Value.absent()
            : Value(doneSegments),
        totalSegments: totalSegments == null
            ? const Value.absent()
            : Value(totalSegments),
      ),
    );
  }

  /// 起下即写本地路径（半成品试播用；markDone 完成时仍会重写）。
  Future<void> setLocalPath(int id, String localPath) {
    return (_db.update(_db.downloads)..where((t) => t.id.equals(id))).write(
      DownloadsCompanion(localPath: Value(localPath)),
    );
  }

  Future<void> markDone(int id, String localPath) {
    return (_db.update(_db.downloads)..where((t) => t.id.equals(id))).write(
      DownloadsCompanion(
        status: Value(DownloadStatus.done.name),
        localPath: Value(localPath),
      ),
    );
  }

  Future<void> resetProgress(int id) {
    return (_db.update(_db.downloads)..where((t) => t.id.equals(id))).write(
      DownloadsCompanion(
        status: Value(DownloadStatus.queued.name),
        receivedBytes: Value(0),
        doneSegments: Value(0),
      ),
    );
  }

  Future<void> remove(int id) {
    return (_db.delete(_db.downloads)..where((t) => t.id.equals(id))).go();
  }
}

final downloadsRepositoryProvider = Provider<DownloadsRepository>(
  (ref) => DownloadsRepository(ref.watch(databaseProvider)),
);
