import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.fontSize,
    required this.lineHeight,
    required this.radius,
    required this.onTap,
  });

  final String label;
  final double fontSize;
  final double lineHeight;
  final double radius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTokens.mint.primary,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: Center(
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              height: lineHeight / fontSize,
              color: AppTokens.surface,
            ),
          ),
        ),
      ),
    );
  }
}
