part of 'database.dart';

/// 追番进度：按 (sourcePackage, bangumiUrl) 唯一，记录看到第几集。
class Follows extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get sourcePackage => text()();
  TextColumn get bangumiUrl => text()();
  TextColumn get title => text()();
  TextColumn get cover => text().withDefault(const Constant(''))();

  /// 当前进度与已知总集数（未知为 0）。
  IntColumn get currentEpisode => integer().withDefault(const Constant(0))();
  IntColumn get totalEpisode => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {sourcePackage, bangumiUrl},
  ];
}

/// 搜索历史：keyword 唯一去重，重复搜索更新时间戳置顶。
/// searchedAt 用毫秒整型——drift 的 dateTime 默认秒级精度，
