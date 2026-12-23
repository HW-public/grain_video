import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

class PlusSparkPainter extends CustomPainter {
  const PlusSparkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 14);
    final paint = Paint()
      ..color = AppTokens.brandDeep.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(7, 1), const Offset(7, 13), paint);
    canvas.drawLine(const Offset(1, 7), const Offset(13, 7), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(PlusSparkPainter oldDelegate) => false;
}
