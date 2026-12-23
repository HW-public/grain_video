part of 'database.dart';

/// 观看历史：每集一条，按 (sourcePackage, episodeUrl) 唯一，续播取最近一条。
class WatchHistories extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// 插件包名（PluginInfo.package），跨插件区分条目。
  TextColumn get sourcePackage => text()();
  TextColumn get bangumiUrl => text()();
  TextColumn get title => text()();
  TextColumn get cover => text().withDefault(const Constant(''))();
  TextColumn get episodeUrl => text()();
  TextColumn get episodeTitle => text().withDefault(const Constant(''))();

  /// 播放进度（毫秒）。
  IntColumn get positionMs => integer().withDefault(const Constant(0))();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {sourcePackage, episodeUrl},
  ];
}
