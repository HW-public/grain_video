import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/data/db/database.dart';

/// 数据库单例（随 ProviderContainer 生命周期关闭）。
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
