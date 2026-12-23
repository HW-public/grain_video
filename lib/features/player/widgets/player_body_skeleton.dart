import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/skeleton_box.dart';
import 'package:grain_video/core/widgets/skeleton_pulse.dart';
import 'package:grain_video/features/player/widgets/episode_list.dart';

/// 播放页正文骨架：与 `PlayerPortraitBody` 首屏同构（标题/副标题/三列操作/
/// 简介/选集头/4 列网格/图例行），首次详情加载期间占位。
class PlayerBodySkeleton extends StatelessWidget {
  const PlayerBodySkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 24),
        children: [
          const SkeletonBox(width: 140, height: 24, radius: 4),
          const SizedBox(height: 4),
          const SkeletonBox(width: 110, height: 18, radius: 4),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < 3; i++)
                Expanded(
                  child: Column(
                    children: [
                      const SkeletonBox(width: 20, height: 20, radius: 4),
                      const SizedBox(height: 4),
                      SkeletonBox(width: 26, height: 15, radius: 4),
                    ],
                  ),
                ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, color: AppTokens.divider),
          ),
          const SkeletonBox(width: 36, height: 22, radius: 4),
          const SizedBox(height: 5),
          const SkeletonBox(height: 18, radius: 4),
          const SizedBox(height: 2),
          const SkeletonBox(height: 18, radius: 4),
          const SizedBox(height: 2),
          const Align(
            alignment: Alignment.centerLeft,
            child: SkeletonBox(width: 200, height: 18, radius: 4),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, color: AppTokens.playerLine),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const SkeletonBox(width: 36, height: 22, radius: 4),
              const SizedBox(width: 10),
              const SkeletonBox(width: 44, height: 17, radius: 4),
              const Spacer(),
              SkeletonBox(width: 72, height: 28, radius: 15),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                SkeletonBox(width: 68, height: 28, radius: 15),
              ],
            ],
          ),
          const SizedBox(height: 12),
          for (var row = 0; row < 3; row++) ...[
            Row(
              children: [
                for (var col = 0; col < 4; col++) ...[
                  if (col > 0)
                    const SizedBox(width: SliverEpisodeGrid.cellSpacing),
                  const Expanded(
                    child: SkeletonBox(
                      height: SliverEpisodeGrid.cellHeight,
                      radius: 10,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: SliverEpisodeGrid.cellSpacing),
          ],
          const SizedBox(height: 4),
          Row(
            children: [
              SkeletonBox(width: 10, height: 3, radius: 1.5),
              const SizedBox(width: 4),
              SkeletonBox(width: 44, height: 16, radius: 4),
              const SizedBox(width: 14),
              SkeletonBox(width: 12, height: 12, radius: 6),
              const SizedBox(width: 4),
              SkeletonBox(width: 44, height: 16, radius: 4),
              const Spacer(),
              SkeletonBox(width: 72, height: 14, radius: 4),
            ],
          ),
        ],
      ),
    );
  }
}
