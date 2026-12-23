import 'package:material_ui/material_ui.dart';

import 'package:grain_video/features/onboarding/widgets/chip_icon.dart';

class ChipIconPainter extends CustomPainter {
  const ChipIconPainter(this.icon, this.color);

  final ChipIcon icon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 12);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1143
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (icon) {
      case ChipIcon.play:
        final path = Path()
          ..moveTo(4.2857, 3.6001)
          ..lineTo(4.2857, 10.1144)
          ..lineTo(9.4286, 6.8572)
          ..close();
        canvas.drawPath(path, paint);
      case ChipIcon.comic:
        final path = Path()
          ..moveTo(2.5714, 3.4287)
          ..lineTo(11.1429, 3.4287)
          ..lineTo(11.1429, 11.1429)
          ..lineTo(2.5714, 11.1429)
          ..close();
        canvas.drawPath(path, paint);
        canvas.drawLine(
          const Offset(4.7143, 5.5716),
          const Offset(9, 5.5716),
          paint,
        );
        canvas.drawLine(
          const Offset(4.7143, 7.7143),
          const Offset(7.2857, 7.7143),
          paint,
        );
      case ChipIcon.novel:
        final path = Path()
          ..moveTo(3.4286, 3)
          ..lineTo(9, 3)
          ..cubicTo(9.341, 3, 9.668, 3.1355, 9.9091, 3.3766)
          ..cubicTo(10.1502, 3.6177, 10.2857, 3.9447, 10.2857, 4.2857)
          ..lineTo(10.2857, 10.7143)
          ..lineTo(4.7143, 10.7143)
          ..cubicTo(4.3733, 10.7143, 4.0463, 10.5788, 3.8051, 10.3377)
          ..cubicTo(3.564, 10.0966, 3.4286, 9.7696, 3.4286, 9.4286)
          ..close();
        canvas.drawPath(path, paint);
      case ChipIcon.movie:
        final path = Path()
          ..moveTo(2.5714, 4.2856)
          ..lineTo(11.1429, 4.2856)
          ..lineTo(11.1429, 10.2857)
          ..lineTo(2.5714, 10.2857)
          ..close();
        canvas.drawPath(path, paint);
        canvas.drawLine(
          const Offset(2.5714, 6.4286),
          const Offset(11.1429, 6.4286),
          paint,
        );
        canvas.drawLine(
          const Offset(4.7143, 4.2856),
          const Offset(4.7143, 6.4286),
          paint,
        );
        canvas.drawLine(
          const Offset(7.2857, 4.2856),
          const Offset(7.2857, 6.4286),
          paint,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ChipIconPainter oldDelegate) =>
      oldDelegate.icon != icon || oldDelegate.color != color;
}
