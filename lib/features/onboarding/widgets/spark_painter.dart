import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

class SparkPainter extends CustomPainter {
  const SparkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(11.07, 6.93)
      ..lineTo(18, 9)
      ..lineTo(11.07, 11.07)
      ..lineTo(9, 18)
      ..lineTo(6.93, 11.07)
      ..lineTo(0, 9)
      ..lineTo(6.93, 6.93)
      ..close();
    canvas.save();
    canvas.scale(size.width / 18);
    final scaled = path.transform(
      Matrix4.diagonal3Values(size.width / 18, size.height / 18, 1).storage,
    );
    canvas.restore();
    canvas.drawPath(scaled, Paint()..color = AppTokens.mint.primary);
  }

  @override
  bool shouldRepaint(SparkPainter oldDelegate) => false;
}
