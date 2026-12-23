import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';

/// 第二/三屏共用插画底：浅绿面板 + 白色窗口。
class ArtPanel extends StatelessWidget {
  const ArtPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: const [
        Positioned(
          left: 16,
          top: 68,
          width: 358,
          height: 340,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: OnboardingPalette.artPanel,
              borderRadius: BorderRadius.all(Radius.circular(24)),
            ),
          ),
        ),
        Positioned(
          left: 28,
          top: 84,
          width: 334,
          height: 308,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppTokens.surface,
              borderRadius: BorderRadius.all(Radius.circular(16)),
            ),
          ),
        ),
      ],
    );
  }
}
