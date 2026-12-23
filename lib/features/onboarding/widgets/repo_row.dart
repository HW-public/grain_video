import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/extension_grid_painter.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';

class RepoRow extends StatelessWidget {
  const RepoRow({
    super.key,
    required this.name,
    required this.meta,
    required this.installed,
    required this.installedLabel,
    required this.installLabel,
  });

  final String name;
  final String meta;
  final bool installed;
  final String installedLabel;
  final String installLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 314,
      height: 56,
      decoration: BoxDecoration(
        color: OnboardingPalette.bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 10,
            top: 10,
            width: 36,
            height: 36,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppTokens.mint.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Center(
                child: IgnorePointer(
                  child: CustomPaint(
                    size: Size.square(22),
                    painter: ExtensionGridPainter(),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 56,
            top: 8,
            child: Text(
              name,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 15 / 12.5,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Positioned(
            left: 56,
            top: 30,
            child: Text(
              meta,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w400,
                height: 12 / 10,
                color: AppTokens.textTertiary,
              ),
            ),
          ),
          Positioned(
            left: 244,
            top: 14,
            width: 60,
            height: 28,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: installed
                    ? AppTokens.mint.primaryContainer
                    : AppTokens.surface,
                borderRadius: BorderRadius.circular(16),
                border: installed
                    ? null
                    : Border.all(color: AppTokens.brandDeep),
              ),
              child: Center(
                child: Text(
                  installed ? installedLabel : installLabel,
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    height: 13 / 10.5,
                    color: AppTokens.brandDeep,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
