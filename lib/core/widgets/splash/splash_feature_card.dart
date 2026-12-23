import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/splash/feat_icon.dart';
import 'package:grain_video/core/widgets/splash/feat_icon_painter.dart';

/// 特性卡：白底 r14；左侧 40 圆底图标 + 标题/副标题。
class SplashFeatureCard extends StatelessWidget {
  const SplashFeatureCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final FeatIcon icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTokens.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 16,
            top: 16,
            width: 40,
            height: 40,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTokens.mint.primaryContainer,
              ),
              child: Center(
                child: CustomPaint(
                  size: const Size.square(22),
                  painter: FeatIconPainter(icon),
                ),
              ),
            ),
          ),
          Positioned(
            left: 72,
            top: 15,
            width: 236,
            height: 16,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 16 / 13,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Positioned(
            left: 72,
            top: 40,
            width: 236,
            height: 13,
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w400,
                height: 13 / 11,
                color: AppTokens.textTertiary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
