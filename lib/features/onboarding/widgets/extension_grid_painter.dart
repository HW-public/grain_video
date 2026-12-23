import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

class ExtensionGridPainter extends CustomPainter {
  const ExtensionGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 22);
    final square = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65;
    for (final rect in const [
      Rect.fromLTRB(2.75, 2.75, 9.625, 9.625),
      Rect.fromLTRB(2.75, 12.375, 9.625, 19.25),
      Rect.fromLTRB(12.375, 12.375, 19.25, 19.25),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(1.65)),
        square,
      );
    }
    final plus = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      const Offset(15.8125, 2.75),
      const Offset(15.8125, 9.625),
      plus,
    );
    canvas.drawLine(
      const Offset(12.375, 6.1875),
      const Offset(19.25, 6.1875),
      plus,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(ExtensionGridPainter oldDelegate) => false;
}
