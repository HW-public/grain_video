import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/adaptive_cover.dart';
import 'package:grain_video/core/widgets/hero_cover.dart';

/// 平板海报卡的封面槽（圆角 12）：支持底部进度条、左上/左下角标、
/// 中心播放圆钮与编辑态右上角对勾。尺寸完全由调用方给定。
class TabletPosterCover extends StatelessWidget {
  const TabletPosterCover({
    super.key,
    required this.url,
    required this.heroTag,
    required this.width,
    required this.height,
    this.progress,
    this.progressTrackColor,
    this.topLeft,
    this.bottomLeft,
    this.centerPlay = true,
    this.editSelected,
  });

  final String url;
  final String heroTag;
  final double width;
  final double height;

  /// 0..1 的进度；null 时不画底部进度轨道。
  final double? progress;
  final Color? progressTrackColor;
  final Widget? topLeft;
  final Widget? bottomLeft;
  final bool centerPlay;

  /// 非 null 时处于编辑模式：在右上角画选中态圆圈。
  final bool? editSelected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(12);
    final fraction = progress?.clamp(0.0, 1.0);
    return SizedBox(
      width: width,
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final coverW = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : width;
          return Stack(
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: radius,
                  child: url.isEmpty
                      ? ColoredBox(
                          color: cs.primary.withValues(alpha: 0.15),
                          child: Icon(
                            Icons.image_outlined,
                            size: 28,
                            color: cs.primary,
                          ),
                        )
                      : HeroCover(
                          tag: heroTag,
                          child: AdaptiveCover(
                            url: url,
                            width: coverW,
                            height: height,
                          ),
                        ),
                ),
              ),
              if (fraction != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 4,
                  child: ColoredBox(
                    color:
                        progressTrackColor ??
                        Colors.black.withValues(alpha: 0.22),
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: fraction,
                      child: ColoredBox(color: AppTokens.mint.primary),
                    ),
                  ),
                ),
              if (centerPlay)
                Center(
                  child: IgnorePointer(
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.92),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        size: 20,
                        color: AppTokens.brandDeep,
                      ),
                    ),
                  ),
                ),
              if (topLeft != null)
                Positioned(
                  left: 10,
                  top: 10,
                  child: IgnorePointer(child: topLeft!),
                ),
              if (bottomLeft != null)
                Positioned(
                  left: 10,
                  bottom: fraction != null ? 32 : 10,
                  child: IgnorePointer(child: bottomLeft!),
                ),
              if (editSelected != null)
                Positioned(
                  right: 10,
                  top: 10,
                  child: Icon(
                    editSelected!
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: 24,
                    color: editSelected! ? cs.primary : Colors.white,
                    shadows: const [
                      Shadow(color: Colors.black26, blurRadius: 4),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
