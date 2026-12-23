part of 'database.dart';

/// HLS 任务用 totalSegments/doneSegments 计段进度，直连文件用字节进度。
class Downloads extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// 插件包名 + 集地址（重试/去重键）。
  TextColumn get sourcePackage => text()();
  TextColumn get bangumiUrl => text()();
  TextColumn get episodeUrl => text()();
  TextColumn get title => text()();
  TextColumn get cover => text().withDefault(const Constant(''))();
  TextColumn get episodeTitle => text().withDefault(const Constant(''))();

  /// callWatch 解析结果（streamUrl + headers JSON），queued 时先解析好。
  TextColumn get streamUrl => text().withDefault(const Constant(''))();
  TextColumn get headersJson => text().withDefault(const Constant(''))();

  /// 本地文件路径（done 后可离线播放）。
  TextColumn get localPath => text().withDefault(const Constant(''))();
  TextColumn get status => text().withDefault(const Constant('queued'))();

  /// 最近一次失败原因（成功/进行中为空）。
  TextColumn get errorMsg => text().withDefault(const Constant(''))();
  IntColumn get totalBytes => integer().withDefault(const Constant(0))();
  IntColumn get receivedBytes => integer().withDefault(const Constant(0))();
  IntColumn get totalSegments => integer().withDefault(const Constant(0))();
  IntColumn get doneSegments => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {sourcePackage, episodeUrl},
  ];
}
