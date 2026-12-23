import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/skeleton_pulse.dart';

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
    final t = SkeletonPulse.progressOf(context);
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
