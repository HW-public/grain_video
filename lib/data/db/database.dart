import 'package:drift/drift.dart';

import 'package:grain_video/core/services/app_logger.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:grain_video/core/constants/log_tags.dart';

part 'watch_histories_table.dart';
part 'favorites_table.dart';
part 'follows_table.dart';
part 'search_histories_table.dart';
part 'downloads_table.dart';
part 'database.g.dart';

/// 迁移约定：schemaVersion 从 1 开始，每次表结构变更 +1；
/// 迁移写 onUpgrade，禁止 Destructive。
@DriftDatabase(
  tables: [WatchHistories, Favorites, Follows, SearchHistories, Downloads],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(driftDatabase(name: 'grain_video'));

  /// 测试用：注入内存连接。
  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      // v1 → v2：新增搜索历史表。
      if (from < 2) {
        await m.createTable(searchHistories);
      }
      // v2 → v3：新增下载任务表（createTable 按当前定义建，已含 errorMsg）。
      if (from < 3) {
        await m.createTable(downloads);
      }
      // v3 → v4：下载任务表加失败原因列。
      // 用 PRAGMA 实测列是否存在而非纯版本区间判断：开发期装过
      // 「表定义已含 errorMsg 但 schemaVersion 仍为 3」的构建时，
      // 库里版本是 3 而列已存在，盲目 addColumn 会重复列崩溃。
      if (from < 4) {
        AppLogger.i(LogTag.db, 'migration v$from -> v$to');
      }
      if (from >= 3 && from < 4) {
        final cols = await m.database
            .customSelect('PRAGMA table_info(downloads)')
            .get();
        final hasErrorMsg = cols.any(
          (row) => row.read<String>('name') == 'error_msg',
        );
        if (!hasErrorMsg) {
          await m.addColumn(downloads, downloads.errorMsg);
        }
      }
      // v4 → v5：历史记录补集序号，并合并旧版本因切线路产生的同番同集重复行。
      if (from < 5) {
        final cols = await m.database
            .customSelect('PRAGMA table_info(watch_histories)')
            .get();
        final hasEpisodeIndex = cols.any(
          (row) => row.read<String>('name') == 'episode_index',
        );
        if (!hasEpisodeIndex) {
          await m.addColumn(watchHistories, watchHistories.episodeIndex);
        }
        final rows = await m.database
            .customSelect(
              'SELECT id, source_package, bangumi_url, episode_title, updated_at '
              'FROM watch_histories ORDER BY updated_at, id',
            )
            .get();
        final groups = <String, List<QueryRow>>{};
        for (final row in rows) {
          final title = row.read<String>('episode_title');
          final number = legacyHistoryEpisodeNumber(title);
          if (number == null) continue;
          final key =
              '${row.read<String>('source_package')}\u0000'
              '${row.read<String>('bangumi_url')}\u0000$number';
          groups.putIfAbsent(key, () => []).add(row);
        }
        for (final group in groups.values) {
          if (group.length < 2) continue;
          // 组内按时间升序，保留最后一条（最新），其余按主键逐条删除。
          for (final row in group.sublist(0, group.length - 1)) {
            await m.database.customStatement(
              'DELETE FROM watch_histories WHERE id = ?',
              [row.read<int>('id')],
            );
          }
        }
      }
    },
  );
}
