import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/chip_icon.dart';
import 'package:grain_video/features/onboarding/widgets/chip_icon_painter.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';

class FloatingChip extends StatelessWidget {
  const FloatingChip({
    super.key,
    required this.label,
    required this.tileColor,
    required this.iconColor,
    required this.icon,
  });

  final String label;
  final Color tileColor;
  final Color iconColor;
  final ChipIcon icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 94,
      height: 38,
      decoration: BoxDecoration(
        color: AppTokens.surface,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: OnboardingPalette.cardBorder),
        boxShadow: [
          BoxShadow(
            color: OnboardingPalette.chipShadow.withValues(alpha: 0.07),
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            left: 8,
            top: 7,
            width: 24,
            height: 24,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: tileColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Center(
                child: IgnorePointer(
                  child: CustomPaint(
                    size: const Size.square(12),
                    painter: ChipIconPainter(icon, iconColor),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 38,
            top: 10,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 15 / 12,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
