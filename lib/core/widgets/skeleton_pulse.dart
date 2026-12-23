import 'package:material_ui/material_ui.dart';

/// 光带驱动器：包住一组骨架块，用整幅 ShaderMask 扫光。
///
/// 加载态用骨架占位替代转圈——布局先行稳定，视觉等待感更轻。
/// 动画由 [SkeletonPulse] 统一驱动：整块骨架共享**同一道光带**——光带
/// 横穿整个骨架区域（不是每个块各扫各的），块只是被光照亮的部分。
class SkeletonPulse extends StatefulWidget {
  const SkeletonPulse({super.key, required this.child});

  final Widget child;

  /// 当前光带进度；无驱动器（裸用骨架块）时为 -1。
  static double progressOf(BuildContext context) => _PulseScope.of(context);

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
