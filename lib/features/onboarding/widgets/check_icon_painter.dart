import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

class CheckIconPainter extends CustomPainter {
  const CheckIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 18;
    canvas.save();
    canvas.scale(scale);
    canvas.drawCircle(
      const Offset(9, 9),
      7.5,
      Paint()..color = AppTokens.brandDeep,
    );
    final check = Path()
      ..moveTo(6, 9.15)
      ..lineTo(7.95, 11.1)
      ..lineTo(12, 7.125);
    canvas.drawPath(
      check,
      Paint()
        ..color = AppTokens.surface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(CheckIconPainter oldDelegate) => false;
}
