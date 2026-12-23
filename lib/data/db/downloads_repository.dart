import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/constants/download_status.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';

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
