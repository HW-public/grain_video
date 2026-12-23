import 'package:grain_video/extension/models.dart';

/// 一条聚合结果：番剧条目 + 来源插件（元数据）。
class SearchHit {
  const SearchHit({required this.item, required this.source});

  final BangumiItem item;
  final PluginInfo source;

  @override
  String toString() => 'SearchHit(${item.title} @ ${source.name})';
}
