part of 'database.dart';

/// 收藏：按 (sourcePackage, bangumiUrl) 唯一。
class Favorites extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get sourcePackage => text()();
  TextColumn get bangumiUrl => text()();
  TextColumn get title => text()();
  TextColumn get cover => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {sourcePackage, bangumiUrl},
  ];
}
