import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/check_icon_painter.dart';

class Bullet extends StatelessWidget {
  const Bullet({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const IgnorePointer(
          child: CustomPaint(
            size: Size.square(18),
            painter: CheckIconPainter(),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            height: 15 / 12,
            color: AppTokens.textSecondary,
          ),
        ),
      ],
    );
  }
}
