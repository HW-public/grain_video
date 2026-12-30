import 'package:grain_video/extension/models.dart';

/// 首页聚合流条目：插件条目 + 所属插件包名（跳转 src / Hero tag 用）。
class HomeFeedItem {
  const HomeFeedItem({required this.item, required this.package});

  final BangumiItem item;

  /// 所属插件包名（item 来自该源的 latest 或 category 结果）。
  final String package;
}
