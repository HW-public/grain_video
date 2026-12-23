import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/me/widgets/feedback_dashed_box_painter.dart';
import 'package:grain_video/features/me/widgets/feedback_svgs.dart';

class FeedbackUploadBar extends StatelessWidget {
  const FeedbackUploadBar({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: CustomPaint(
        painter: const FeedbackDashedBoxPainter(),
        child: SizedBox(
          height: 66,
          width: double.infinity,
          child: Row(
            children: [
              const SizedBox(width: 14),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppTokens.feedbackDiagBg,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Center(
                  child: SvgPicture.string(
                    FeedbackSvgs.plus,
                    width: 18,
                    height: 18,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 15 / 12.5,
                        fontWeight: FontWeight.w500,
                        color: AppTokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 5),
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
              const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    );
  }
}
