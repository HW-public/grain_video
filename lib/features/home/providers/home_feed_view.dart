import 'package:grain_video/features/home/providers/home_feed_item.dart';

/// 首页顺序分批流的状态。
class HomeFeedView {
  const HomeFeedView({
    required this.items,
    required this.hasMore,
    required this.loadingMore,
  });

  /// 已展示的条目（当前源取尽后才追加下一个源的批次）。
  final List<HomeFeedItem> items;

  /// 是否还有未展示内容（当前源缓存未吐完，或后面还有未尝试的源）。
  final bool hasMore;

  /// 正在触底追加（已有网格保留，底部显示小转圈）。
  final bool loadingMore;
}
