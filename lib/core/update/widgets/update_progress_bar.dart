import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

class UpdateProgressBar extends StatelessWidget {
  const UpdateProgressBar({
    super.key,
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final Color color;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppTokens.radiusChip),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            backgroundColor: trackColor,
            valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerRight,
          child: Text(
            '${(progress * 100).toStringAsFixed(0)}%',
            style: const TextStyle(fontSize: 11, color: AppTokens.textTertiary),
          ),
        ),
      ],
    );
  }
}
