import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';

class DemoTab extends StatelessWidget {
  const DemoTab({super.key, required this.label, required this.selected});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? AppTokens.mint.primaryContainer : AppTokens.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: selected
              ? AppTokens.mint.primary
              : OnboardingPalette.tabBorder,
        ),
      ),
      child: Center(
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            height: 13 / 10.5,
            color: selected ? AppTokens.brandDeep : AppTokens.textSecondary,
          ),
        ),
      ),
    );
  }
}
