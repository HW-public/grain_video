import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';

class DashedHaloPainter extends CustomPainter {
  const DashedHaloPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 314;
    final center = Offset(157 * scale, 157 * scale);
    final rect = Rect.fromCircle(center: center, radius: 149 * scale);
    const count = 72;
    const periodAngle = 2 * math.pi / count;
    final sweep = periodAngle * (5 / 13);
    final paint = Paint()
      ..color = OnboardingPalette.haloRing.withValues(alpha: 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4 * scale;
    for (var i = 0; i < count; i++) {
      canvas.drawArc(rect, i * periodAngle - sweep / 2, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(DashedHaloPainter oldDelegate) => false;
}
