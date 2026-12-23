import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/feature_icon.dart';

class FeatureIconPainter extends CustomPainter {
  const FeatureIconPainter(this.icon);

  final FeatureIcon icon;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 16);
    final stroke = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (icon) {
      case FeatureIcon.search:
        canvas.drawCircle(const Offset(7, 7), 4.4, stroke);
        canvas.drawLine(const Offset(10.4, 10.4), const Offset(14, 14), stroke);
      case FeatureIcon.extension:
        final square = Paint()
          ..color = AppTokens.brandDeep
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4;
        for (final rect in const [
          Rect.fromLTRB(2, 2, 7, 7),
          Rect.fromLTRB(9, 2, 14, 7),
          Rect.fromLTRB(2, 9, 7, 14),
        ]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(1.4)),
            square,
          );
        }
        canvas.drawLine(
          const Offset(11.5, 9.5),
          const Offset(11.5, 13.5),
          stroke,
        );
        canvas.drawLine(
          const Offset(9.5, 11.5),
          const Offset(13.5, 11.5),
          stroke,
        );
      case FeatureIcon.download:
        canvas.drawLine(const Offset(8, 2.5), const Offset(8, 10), stroke);
        final arrow = Path()
          ..moveTo(5.2, 7.4)
          ..lineTo(8, 10.2)
          ..lineTo(10.8, 7.4);
        canvas.drawPath(arrow, stroke);
        canvas.drawLine(
          const Offset(2.5, 12.8),
          const Offset(13.5, 12.8),
          stroke,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(FeatureIconPainter oldDelegate) =>
      oldDelegate.icon != icon;
}
