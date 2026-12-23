import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/me/widgets/feedback_diag_toggle.dart';
import 'package:grain_video/features/me/widgets/feedback_svgs.dart';

class FeedbackDiagCard extends StatelessWidget {
  const FeedbackDiagCard({
    super.key,
    required this.enabled,
    required this.onChanged,
  });

  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 72),
      padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppTokens.feedbackDiagBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Center(
              child: SvgPicture.string(
                FeedbackSvgs.brandLogo,
                width: 26,
                height: 26,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  FlutterI18n.translate(context, 'feedback.diagTitle'),
                  style: const TextStyle(
                    fontSize: 14,
                    height: 17 / 14,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.feedbackMintInk,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  FlutterI18n.translate(context, 'feedback.diagSubtitle'),
                  style: const TextStyle(
                    fontSize: 10.5,
                    height: 13 / 10.5,
                    color: AppTokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FeedbackDiagToggle(enabled: enabled, onChanged: onChanged),
        ],
      ),
    );
  }
}
