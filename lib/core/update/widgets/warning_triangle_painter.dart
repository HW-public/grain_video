import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

/// 30×30 警示三角（Figma 320:14680）。
class WarningTrianglePainter extends CustomPainter {
  const WarningTrianglePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTokens.updateForceIcon
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(15, 4.5)
      ..lineTo(26.5, 24.5)
      ..lineTo(3.5, 24.5)
      ..close();
    canvas.drawPath(path, paint);
    canvas.drawLine(const Offset(15, 12), const Offset(15, 18.5), paint);
    canvas.drawCircle(
      const Offset(15, 21.5),
      1.3,
      Paint()..color = paint.color,
    );
  }

  @override
  bool shouldRepaint(WarningTrianglePainter oldDelegate) => false;
}
