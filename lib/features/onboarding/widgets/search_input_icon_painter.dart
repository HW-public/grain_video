import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

class SearchInputIconPainter extends CustomPainter {
  const SearchInputIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 18);
    final paint = Paint()
      ..color = AppTokens.textTertiary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(const Offset(8.25, 8.25), 4.875, paint);
    canvas.drawLine(const Offset(12, 12), const Offset(15, 15), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(SearchInputIconPainter oldDelegate) => false;
}
