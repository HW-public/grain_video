import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';

class SearchResultCard extends StatelessWidget {
  const SearchResultCard({
    super.key,
    required this.title,
    required this.source,
    required this.coverColor,
  });

  final String title;
  final String source;
  final Color coverColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 148,
      height: 88,
      decoration: BoxDecoration(
        color: OnboardingPalette.bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 8,
            top: 8,
            width: 50,
            height: 68,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: coverColor,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          Positioned(
            left: 66,
            top: 16,
            width: 76,
            child: Text(
              title,
              maxLines: 2,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                height: 14 / 11.5,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Positioned(
            left: 66,
            top: 42,
            width: 64,
            height: 20,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppTokens.mint.primaryContainer,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Center(
                child: Text(
                  source,
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w500,
                    height: 11 / 9.5,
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
