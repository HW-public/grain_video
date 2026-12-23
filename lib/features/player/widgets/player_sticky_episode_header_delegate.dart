import 'package:material_ui/material_ui.dart';

/// 吸顶选集头 delegate：min/max 固定且 build 返回等高 SizedBox，
/// 避免 pinned header 的 layoutExtent 断言（曾用可变高度白屏）。
class StickyEpisodeHeaderDelegate extends SliverPersistentHeaderDelegate {
  StickyEpisodeHeaderDelegate({required this.extent, required this.child});

  final double extent;
  final Widget child;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ClipRect(
      child: SizedBox(height: extent, child: child),
    );
  }

  @override
  bool shouldRebuild(covariant StickyEpisodeHeaderDelegate oldDelegate) =>
      oldDelegate.extent != extent || oldDelegate.child != child;
}
