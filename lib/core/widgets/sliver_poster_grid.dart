import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/bangumi_card.dart';
import 'package:grain_video/core/widgets/cover_ratio.dart';

/// 按海报真实宽高比排布的瀑布流 sliver（替代 flutter_staggered_grid_view
/// 的 SliverMasonryGrid）。
///
/// 背景：SliverMasonryGrid 在短分区中各列高度不一致时，部分列的已布局子项
/// 先于其他列回收；继续向下滚动会触发其前向子项回填逻辑，误发负向
/// scrollOffsetCorrection，整页向上回跳数百像素（真机与组件测试均复现）。
///
/// 这里改用 Flutter 原生 [SliverGrid]：子项大致按主轴距升序排布（贪心放入
/// 当前最短列，新卡起点单调不减），坐标与总高在布局前即可精确算出，
/// 不依赖猜测回填，滚动中不会产生偏移修正。
class SliverPosterGrid extends StatefulWidget {
  const SliverPosterGrid({
    super.key,
    required this.itemCount,
    required this.coverUrlOf,
    required this.itemBuilder,
    this.padding = const EdgeInsets.fromLTRB(
      AppTokens.space4,
      0,
      AppTokens.space4,
      9,
    ),
    this.mainAxisSpacing = PosterGrid.gap,
    this.crossAxisSpacing = PosterGrid.gap,
  });

  final int itemCount;
  final String Function(int index) coverUrlOf;
  final Widget Function(BuildContext context, int index, double cardWidth)
  itemBuilder;
  final EdgeInsets padding;
  final double mainAxisSpacing;
  final double crossAxisSpacing;

  @override
  State<SliverPosterGrid> createState() => _SliverPosterGridState();
}

class _SliverPosterGridState extends State<SliverPosterGrid> {
  @override
  void initState() {
    super.initState();
    _watchRatios();
  }

  @override
  void didUpdateWidget(SliverPosterGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    _watchRatios();
  }

  void _watchRatios() {
    for (var i = 0; i < widget.itemCount; i++) {
      CoverRatio.resolve(widget.coverUrlOf(i), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: widget.padding,
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final columns = PosterGrid.columns(constraints.crossAxisExtent);
          final cardWidth = PosterGrid.cardWidth(
            constraints.crossAxisExtent,
            columns,
            gap: widget.crossAxisSpacing,
          );
          final scaler = MediaQuery.textScalerOf(context);
          final heights = <double>[
            for (var i = 0; i < widget.itemCount; i++)
              BangumiCard.gridHeight(
                cardWidth,
                scaler,
                hasSubtitle: false,
                coverRatio: CoverRatio.clamp(
                  CoverRatio.of(widget.coverUrlOf(i)) ??
                      BangumiCard.fallbackCoverRatio,
                ),
              ),
          ];
          return SliverGrid(
            gridDelegate: _MasonryGridDelegate(
              crossAxisCount: columns,
              mainAxisSpacing: widget.mainAxisSpacing,
              crossAxisSpacing: widget.crossAxisSpacing,
              heights: heights,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) => widget.itemBuilder(context, i, cardWidth),
              childCount: widget.itemCount,
            ),
          );
        },
      ),
    );
  }
}

/// 允许主轴距按卡片自然高度伸缩（文字字体差异不触发紧约束溢出），
/// 列位置与列间距仍使用 [SliverGridGeometry.mainAxisExtent] 精确计算。
class _MasonryGeometry extends SliverGridGeometry {
  const _MasonryGeometry({
    required super.scrollOffset,
    required super.crossAxisOffset,
    required super.mainAxisExtent,
    required super.crossAxisExtent,
  });

  @override
  BoxConstraints getBoxConstraints(SliverConstraints constraints) =>
      constraints.asBoxConstraints(crossAxisExtent: crossAxisExtent);
}

class _MasonryGridDelegate extends SliverGridDelegate {
  const _MasonryGridDelegate({
    required this.crossAxisCount,
    required this.mainAxisSpacing,
    required this.crossAxisSpacing,
    required this.heights,
  });

  final int crossAxisCount;
  final double mainAxisSpacing;
  final double crossAxisSpacing;
  final List<double> heights;

  @override
  _MasonryGridLayout getLayout(SliverConstraints constraints) {
    final crossExtent = constraints.crossAxisExtent;
    final cardWidth =
        (crossExtent - crossAxisSpacing * (crossAxisCount - 1)) /
        crossAxisCount;
    final columnOffsets = List<double>.filled(crossAxisCount, 0);
    final geometries = <SliverGridGeometry>[];
    final reverse = axisDirectionIsReversed(constraints.crossAxisDirection);
    for (var i = 0; i < heights.length; i++) {
      final col = columnOffsets.indexOf(columnOffsets.reduce(math.min));
      final offset = columnOffsets[col];
      final x = col * (cardWidth + crossAxisSpacing);
      geometries.add(
        _MasonryGeometry(
          scrollOffset: offset,
          crossAxisOffset: reverse ? crossExtent - x - cardWidth : x,
          mainAxisExtent: heights[i],
          crossAxisExtent: cardWidth,
        ),
      );
      columnOffsets[col] = offset + heights[i] + mainAxisSpacing;
    }
    final maxOffset = heights.isEmpty
        ? 0.0
        : columnOffsets.reduce(math.max) - mainAxisSpacing;
    return _MasonryGridLayout(geometries, maxOffset);
  }

  @override
  bool shouldRelayout(covariant _MasonryGridDelegate oldDelegate) {
    return crossAxisCount != oldDelegate.crossAxisCount ||
        mainAxisSpacing != oldDelegate.mainAxisSpacing ||
        crossAxisSpacing != oldDelegate.crossAxisSpacing ||
        heights != oldDelegate.heights;
  }
}

class _MasonryGridLayout extends SliverGridLayout {
  const _MasonryGridLayout(this._geometries, this._maxScrollOffset);

  final List<SliverGridGeometry> _geometries;
  final double _maxScrollOffset;

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) {
    for (var i = 0; i < _geometries.length; i++) {
      if (_geometries[i].trailingScrollOffset > scrollOffset) return i;
    }
    return _geometries.length;
  }

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) {
    for (var i = _geometries.length - 1; i >= 0; i--) {
      if (_geometries[i].scrollOffset < scrollOffset) return i;
    }
    return 0;
  }

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) => _geometries[index];

  @override
  double computeMaxScrollOffset(int childCount) => _maxScrollOffset;
}
