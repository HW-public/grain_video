import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/splash/feat_icon.dart';
import 'package:grain_video/core/widgets/splash/feat_icon_painter.dart';

/// 特性卡：白底 r14；左侧 40 圆底图标 + 标题/副标题。
/// 默认内部偏移对应手机 326×72 稿；iPad 横排卡传入对应偏移即可。
class SplashFeatureCard extends StatelessWidget {
  const SplashFeatureCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.iconLeft = 16,
    this.iconTop = 16,
    this.textLeft = 72,
    this.textRight = 18,
    this.titleTop = 15,
    this.subTop = 40,
    this.titleFontSize = 13,
    this.subFontSize = 11,
    this.titleLineH = 16,
    this.subLineH = 13,
    this.iconInnerSize = 22,
    this.borderColor,
  });

  final FeatIcon icon;
  final String title;
  final String subtitle;
  final double iconLeft;
  final double iconTop;
  final double textLeft;
  final double textRight;
  final double titleTop;
  final double subTop;
  final double titleFontSize;
  final double subFontSize;
  final double titleLineH;
  final double subLineH;
  final double iconInnerSize;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      child: Stack(
        children: [
          Positioned(
            left: iconLeft,
            top: iconTop,
            width: 40,
            height: 40,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTokens.mint.primaryContainer,
              ),
              child: Center(
                child: CustomPaint(
                  size: Size.square(iconInnerSize),
                  painter: FeatIconPainter(icon),
                ),
              ),
            ),
          ),
          Positioned(
            left: textLeft,
            right: textRight,
            top: titleTop,
            height: titleLineH,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: titleFontSize,
                fontWeight: FontWeight.w600,
                height: titleLineH / titleFontSize,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Positioned(
            left: textLeft,
            right: textRight,
            top: subTop,
            height: subLineH,
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: subFontSize,
                fontWeight: FontWeight.w400,
                height: subLineH / subFontSize,
                color: AppTokens.textTertiary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
