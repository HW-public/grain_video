import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/theme/tokens.dart';

/// 骨架屏套件（帧 86:213 范式：中性灰圆角块 + 光带扫过）。
///
/// 加载态用骨架占位替代转圈——布局先行稳定，视觉等待感更轻。
/// 动画由 [SkeletonPulse] 统一驱动：整块骨架共享**同一道光带**——光带
/// 横穿整个骨架区域（不是每个块各扫各的），块只是被光照亮的部分。

/// 光带驱动器：包住一组骨架块，用整幅 ShaderMask 扫光。
class SkeletonPulse extends StatefulWidget {
  const SkeletonPulse({super.key, required this.child});

  final Widget child;

  @override
  State<SkeletonPulse> createState() => _SkeletonPulseState();
}

class _SkeletonPulseState extends State<SkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    // 不透明底色：ShaderMask(srcATop) 按目标 alpha 上色，骨架块须不透明
    // 才能被整幅光带完整着色；底色与块自身颜色一致，光带外看不出接缝。
    final base = Color.alphaBlend(
      cs.onSurface.withValues(alpha: 0.07),
      theme.scaffoldBackgroundColor,
    );
    // 扫过的是「光」：亮色主题高透白提亮，深色主题压低强度。
    final highlight = Color.alphaBlend(
      Colors.white.withValues(alpha: isDark ? 0.10 : 0.32),
      base,
    );
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        // 光带中心 -1.18 → 1.18（±1 是区域左右边缘），两端都在区域外，
        // 循环接缝不可见；±0.18 约为区域宽度的 18%，软边过渡。
        final center = -1.18 + 2.36 * t;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(center - 0.18, 0),
            end: Alignment(center + 0.18, 0),
            colors: [base, highlight, base],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(bounds),
          child: _PulseScope(progress: t, child: child!),
        );
      },
      child: widget.child,
    );
  }
}

class _PulseScope extends InheritedWidget {
  const _PulseScope({required this.progress, required super.child});

  /// 0..1 的光带进度；无驱动器时为 -1（静态灰块）。
  final double progress;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PulseScope>()?.progress ??
      -1.0;

  // 块自身颜色只需区分「在驱动器内（不透明）/裸用（半透明）」，
  // 无需逐帧重建骨架内容。
  @override
  bool updateShouldNotify(_PulseScope oldWidget) =>
      (progress < 0) != (oldWidget.progress < 0);
}

/// 单个骨架块：中性灰圆角矩形，随 [SkeletonPulse] 扫光（无驱动器时常显）。
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = AppTokens.radiusCard,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final t = _PulseScope.of(context);
    // 在 SkeletonPulse 内：不透明底色，交给整幅 ShaderMask 上色；
    // 裸用（无驱动器）：保持原来的半透明灰块。
    final color = t < 0
        ? cs.onSurface.withValues(alpha: 0.07)
        : Color.alphaBlend(
            cs.onSurface.withValues(alpha: 0.07),
            theme.scaffoldBackgroundColor,
          );
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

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

/// 封面卡网格骨架（首页「最近更新」/搜索结果同形）：
/// 封面 + 标题行 + 副标行，与 BangumiCard 布局同构；
/// 封面按 2:3 竖海报回退比例占位（与卡片解析出真实比例前的形态一致）。
///
/// 列数走 [PosterGrid]（与真实网格同源），否则加载态两列、出数据后变四列，
/// 骨架会跳一下。
class SkeletonBangumiGrid extends StatelessWidget {
  const SkeletonBangumiGrid({super.key, this.rows = 2});

  /// 行数。
  final int rows;

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.space4,
          0,
          AppTokens.space4,
          9,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = PosterGrid.gap;
            final columns = PosterGrid.columns(constraints.maxWidth);
            final cardWidth = PosterGrid.cardWidth(
              constraints.maxWidth,
              columns,
            );
            final coverHeight = cardWidth / AppTokens.coverRatioComic;
            return Column(
              children: [
                for (var r = 0; r < rows; r++) ...[
                  if (r > 0) const SizedBox(height: gap),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var c = 0; c < columns; c++) ...[
                        if (c > 0) const SizedBox(width: gap),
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
