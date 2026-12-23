import 'package:material_ui/material_ui.dart';

import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_metrics.dart';

class SkipButton extends StatelessWidget {
  const SkipButton({
    super.key,
    required this.top,
    required this.width,
    required this.fontSize,
    required this.height,
    required this.onTap,
  });

  final double top;
  final double width;
  final double fontSize;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: onboardingDesignWidth - 314 - width,
      top: top - 8,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: SizedBox(
            width: width,
            child: Text(
              FlutterI18n.translate(context, 'onboarding.skip'),
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w400,
                height: height / fontSize,
                color: AppTokens.textTertiary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
