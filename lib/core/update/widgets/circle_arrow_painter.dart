import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

/// 30×30 圆形向上箭头（Figma 320:13951）。
class CircleArrowPainter extends CustomPainter {
  const CircleArrowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final center = size.center(Offset.zero);
    canvas.drawCircle(center, 10.5, paint);
    final path = Path()
      ..moveTo(center.dx, center.dy + 5.5)
      ..lineTo(center.dx, center.dy - 5.5)
      ..moveTo(center.dx - 4, center.dy - 1.5)
      ..lineTo(center.dx, center.dy - 5.5)
      ..lineTo(center.dx + 4, center.dy - 1.5);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(CircleArrowPainter oldDelegate) => false;
}
