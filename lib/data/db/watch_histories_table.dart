part of 'database.dart';

/// 旧历史标题里可安全用于跨线路匹配的集号；无法确认是集号时返回 null。
int? legacyHistoryEpisodeNumber(String title) {
  final match = RegExp(
    r'^(?:第\s*|EP\s*)?0*(\d+)\s*(?:集|话|期|回)?$',
    caseSensitive: false,
  ).firstMatch(title.trim());
  return match == null ? null : int.tryParse(match.group(1)!);
}

/// 观看历史：每集一条。播放 URL 随线路变化，集序号用于跨线路识别同一集。
class WatchHistories extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// 插件包名（PluginInfo.package），跨插件区分条目。
  TextColumn get sourcePackage => text()();
  TextColumn get bangumiUrl => text()();
  TextColumn get title => text()();
  TextColumn get cover => text().withDefault(const Constant(''))();
  TextColumn get episodeUrl => text()();
  TextColumn get episodeTitle => text().withDefault(const Constant(''))();

  /// 在当前线路中的 0 基集序号；-1 = 旧数据尚未补齐。
  IntColumn get episodeIndex => integer().withDefault(const Constant(-1))();

  /// 播放进度（毫秒）。
  IntColumn get positionMs => integer().withDefault(const Constant(0))();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {sourcePackage, episodeUrl},
  ];
}
