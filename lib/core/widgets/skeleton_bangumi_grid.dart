import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/skeleton_box.dart';
import 'package:grain_video/core/widgets/skeleton_pulse.dart';

/// 封面卡网格骨架（首页分类聚合流 / 搜索结果同形）：
/// 封面 + 标题行 + 副标行，与 BangumiCard 布局同构；
/// 封面按 2:3 竖海报回退比例占位（与卡片解析出真实比例前的形态一致）。
///
/// 列数走 [PosterGrid]（与真实网格同源），否则加载态两列、出数据后变四列，
/// 骨架会跳一下。首页按端传入与真实网格一致的 [padding] / [gap]。
class SkeletonBangumiGrid extends StatelessWidget {
  const SkeletonBangumiGrid({
    super.key,
    this.rows = 2,
    this.padding = const EdgeInsets.fromLTRB(
      AppTokens.space4,
      0,
      AppTokens.space4,
      9,
    ),
    this.gap = PosterGrid.gap,
  });

  /// 行数。
  final int rows;

  /// 外内边距（与真实网格一致）。
  final EdgeInsets padding;

  /// 列间距 / 行间距（与真实网格一致）。
  final double gap;

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: Padding(
        padding: padding,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final columns = PosterGrid.columns(constraints.maxWidth);
            final cardWidth = PosterGrid.cardWidth(
              constraints.maxWidth,
              columns,
              gap: gap,
            );
            final coverHeight = cardWidth / AppTokens.coverRatioComic;
            return Column(
              children: [
                for (var r = 0; r < rows; r++) ...[
                  if (r > 0) SizedBox(height: gap),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var c = 0; c < columns; c++) ...[
                        if (c > 0) SizedBox(width: gap),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SkeletonBox(height: coverHeight),
                              const SizedBox(height: 6),
                              SkeletonBox(
                                width: cardWidth * 0.7,
                                height: 18,
                                radius: 4,
                              ),
                              const SizedBox(height: 2),
                              SkeletonBox(
                                width: cardWidth * 0.4,
                                height: 15,
                                radius: 4,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
