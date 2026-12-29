import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/data/db/database.dart';

/// R2-05 schema 守卫：当前表定义与「已发布 schema」的显式快照比对。
///
/// 目的只有一个——**改了表定义却忘升 schemaVersion** 时测试必红。
/// 不加列、不删列，新装用户正常，老用户升级不触发 onUpgrade，
/// 随后任意 select 抛 `no such column`，整页错误态且无法自愈。
///
/// ⚠️ 约定：**加列 / 删列 / 改列（类型、默认值、约束）必须同时**
///   1. 升 [AppDatabase.schemaVersion] 并在 `onUpgrade` 写迁移；
///   2. 更新本文件的 [_expectedSchemaVersion]；
///   3. 更新 [_expectedColumns] 中对应表的列名集合。
/// 三者缺一，本测试即失败并指出是哪张表、缺/多了哪些列。

/// 与 `database.dart` 中的 `schemaVersion` 手工对齐的常量。
const _expectedSchemaVersion = 5;

/// 每张表的期望列名（按 SQLite 实际列名，PRAGMA table_info 的 name）。
const _expectedColumns = <String, Set<String>>{
  'watch_histories': {
    'id',
    'source_package',
    'bangumi_url',
    'title',
    'cover',
    'episode_url',
    'episode_title',
    'episode_index',
    'position_ms',
    'duration_ms',
    'updated_at',
  },
  'favorites': {
    'id',
    'source_package',
    'bangumi_url',
    'title',
    'cover',
    'created_at',
  },
  'follows': {
    'id',
    'source_package',
    'bangumi_url',
    'title',
    'cover',
    'current_episode',
    'total_episode',
    'updated_at',
  },
  'search_histories': {'id', 'keyword', 'searched_at'},
  'downloads': {
    'id',
    'source_package',
    'bangumi_url',
    'episode_url',
    'title',
    'cover',
    'episode_title',
    'stream_url',
    'headers_json',
    'local_path',
    'status',
    'error_msg',
    'total_bytes',
    'received_bytes',
    'total_segments',
    'done_segments',
    'created_at',
  },
};

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('schemaVersion 与守卫常量一致（加列忘升版本会在此失败）', () async {
    // 触发打开 + onCreate(createAll)。
    await db.customSelect('SELECT 1').get();
    expect(
      db.schemaVersion,
      _expectedSchemaVersion,
      reason:
          'AppDatabase.schemaVersion 已变更但 test/data/schema_guard_test.dart '
          '的 _expectedSchemaVersion 未同步；若是新增/删除列，还需更新 '
          '_expectedColumns 并补 onUpgrade 迁移。',
    );
  });

  test('每张表的实际列集合与期望快照一致', () async {
    await db.customSelect('SELECT 1').get();

    final actualTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
        )
        .get();
    // 连 drift 自己的内部表（sqlite_sequence 已排除）也不放过：
    // 新增表必须登记到 _expectedColumns。
    expect(
      actualTables.map((r) => r.read<String>('name')).toSet(),
      _expectedColumns.keys.toSet(),
      reason: '表集合发生变化：新增/删除表必须更新本文件的 _expectedColumns。',
    );

    for (final entry in _expectedColumns.entries) {
      final table = entry.key;
      final rows = await db.customSelect('PRAGMA table_info($table)').get();
      final actual = {for (final r in rows) r.read<String>('name')};

      final added = actual.difference(entry.value);
      final removed = entry.value.difference(actual);

      expect(
        actual,
        entry.value,
        reason:
            '表 $table 的列与快照不一致：'
            '${added.isEmpty ? '' : '新增 {${added.join(', ')}} '}'
            '${removed.isEmpty ? '' : '缺失 {${removed.join(', ')}}'}。'
            '表 $table 新增/删除了列但未升 schemaVersion —— 必须升版本、'
            '补 onUpgrade 迁移，并更新本文件的期望列。',
      );
    }
  });
}
