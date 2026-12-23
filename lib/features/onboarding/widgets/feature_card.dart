import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/feature_icon.dart';
import 'package:grain_video/features/onboarding/widgets/feature_icon_painter.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';

class FeatureCard extends StatelessWidget {
  const FeatureCard({super.key, required this.icon, required this.label});

  final FeatureIcon icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 110,
      height: 78,
      decoration: BoxDecoration(
        color: AppTokens.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 12,
            top: 14,
            width: 28,
            height: 28,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: OnboardingPalette.featureIconBg,
              ),
              child: Center(
                child: IgnorePointer(
                  child: CustomPaint(
                    size: const Size.square(16),
                    painter: FeatureIconPainter(icon),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            top: 52,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                height: 14 / 11.5,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
