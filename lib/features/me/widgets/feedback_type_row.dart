import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/me/widgets/feedback_svgs.dart';
import 'package:grain_video/features/me/widgets/feedback_type_option.dart';

class FeedbackTypeRow extends StatelessWidget {
  const FeedbackTypeRow({
    super.key,
    required this.option,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final FeedbackTypeOption option;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        height: 44,
        foregroundDecoration: selected
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTokens.defaultPalette.primary),
              )
            : null,
        decoration: BoxDecoration(
          color: selected
              ? AppTokens.feedbackDiagBg
              : AppTokens.feedbackFieldBg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            const SizedBox(width: 10),
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: option.tile,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Center(
                child: SvgPicture.string(option.svg, width: 20, height: 20),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 15 / 12.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected
                          ? AppTokens.feedbackMintInk
                          : AppTokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 10.5,
                      height: 13 / 10.5,
                      color: AppTokens.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 8, right: 16),
              child: selected
                  ? SvgPicture.string(FeedbackSvgs.check, width: 14, height: 14)
                  : const SizedBox(width: 14, height: 14),
            ),
          ],
        ),
      ),
    );
  }
}
