import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 骨架屏套件（帧 86:213 范式：中性灰圆角块 + 呼吸脉冲）。
///
/// 加载态用骨架占位替代转圈——布局先行稳定，视觉等待感更轻。
/// 脉冲由 [SkeletonPulse] 统一驱动：同屏多个骨架共享一个动画节拍。

/// 脉冲驱动器：包住一组骨架块，子树内所有 [SkeletonBox] 同步呼吸。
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
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) => _PulseScope(
        // 0.55 ~ 1.0 呼吸区间：低调不晃眼。
        opacity: 0.55 + 0.45 * _controller.value,
        child: child!,
      ),
      child: widget.child,
    );
  }
}

class _PulseScope extends InheritedWidget {
  const _PulseScope({required this.opacity, required super.child});

  final double opacity;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PulseScope>()?.opacity ?? 1.0;

  @override
  bool updateShouldNotify(_PulseScope oldWidget) =>
      opacity != oldWidget.opacity;
}

/// 单个骨架块：中性灰圆角矩形，随 [SkeletonPulse] 呼吸（无驱动器时常显）。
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
    final cs = Theme.of(context).colorScheme;
    return Opacity(
      opacity: _PulseScope.of(context),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: cs.onSurface.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(radius),
        ),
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
/// 两列封面 + 标题行 + 副标行，与 BangumiCard 布局同构；
/// 封面按 2:3 竖海报回退比例占位（与卡片解析出真实比例前的形态一致）。
class SkeletonBangumiGrid extends StatelessWidget {
  const SkeletonBangumiGrid({super.key, this.rows = 2});

  /// 行数（每行两张卡）。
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
            const gap = 10.0;
            final cardWidth = (constraints.maxWidth - gap) / 2;
            final coverHeight = cardWidth / AppTokens.coverRatioComic;
            return Column(
              children: [
                for (var r = 0; r < rows; r++) ...[
                  if (r > 0) const SizedBox(height: gap),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var c = 0; c < 2; c++) ...[
                        if (c > 0) const SizedBox(width: gap),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SkeletonBox(height: coverHeight),
                              const SizedBox(height: 6),
                              SkeletonBox(
                                width: cardWidth * 0.7,
                                height: 14,
                                radius: 4,
                              ),
                              const SizedBox(height: 4),
                              SkeletonBox(
                                width: cardWidth * 0.4,
                                height: 11,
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
