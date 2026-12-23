part of 'database.dart';

/// 同秒连续搜索会并列导致排序不确定；毫秒并列时再按自增 id 倒序兜底。
class SearchHistories extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get keyword => text()();

  /// 搜索时间（Unix 毫秒）。
  IntColumn get searchedAt => integer()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {keyword},
  ];
}

/// 下载任务：按 (sourcePackage, episodeUrl) 唯一。
/// status: queued/downloading/paused/done/failed；
