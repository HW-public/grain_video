import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/skeleton_box.dart';
import 'package:grain_video/core/widgets/skeleton_pulse.dart';

/// 列表行骨架（收藏/追番/历史共用）：封面 + 三行文本，与真实卡片同形。
/// 页面只调封面尺寸/间距，不散写加载占位。
class SkeletonListRows extends StatelessWidget {
  const SkeletonListRows({
    super.key,
    this.rows = 5,
    this.coverWidth = 56,
    this.coverHeight = 76,
    this.rowGap = AppTokens.space2,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppTokens.space4,
      vertical: AppTokens.space2,
    ),
    this.showSummary = true,
  });

  final int rows;
  final double coverWidth;
  final double coverHeight;
  final double rowGap;
  final EdgeInsetsGeometry padding;

  /// 收藏/历史顶部有总数行；追番无。
  final bool showSummary;

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: padding,
        children: [
          if (showSummary) ...[
            const Padding(
              padding: EdgeInsets.only(left: AppTokens.space1),
              child: SkeletonBox(width: 72, height: 12, radius: 4),
            ),
            const SizedBox(height: AppTokens.space2),
          ],
          for (var i = 0; i < rows; i++) ...[
            if (i > 0) SizedBox(height: rowGap),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(
                  width: coverWidth,
                  height: coverHeight,
                  radius: AppTokens.space2,
                ),
                const SizedBox(width: AppTokens.space3),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(height: AppTokens.space1),
                      SkeletonBox(height: 15, radius: 4),
                      SizedBox(height: AppTokens.space2),
                      SkeletonBox(width: 120, height: 12, radius: 4),
                      SizedBox(height: 6),
                      SkeletonBox(width: 96, height: 12, radius: 4),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
