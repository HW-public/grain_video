import 'package:material_ui/material_ui.dart';

/// 缓存清理页的一行数据模型（类别索引 + 文案 key + 图标配色 + 占用量）。
const int cacheImageIndex = 0;
const int cacheHistoryIndex = 1;
const int cacheLogIndex = 2;
const int cacheTempIndex = 3;

class CacheItem {
  const CacheItem({
    required this.index,
    required this.titleKey,
    required this.descKey,
    required this.icon,
    required this.color,
    required this.tileColor,
    required this.iconColor,
    required this.bytes,
  });

  final int index;
  final String titleKey;
  final String descKey;
  final IconData icon;
  final Color color;
  final Color tileColor;
  final Color iconColor;
  final int bytes;
}
