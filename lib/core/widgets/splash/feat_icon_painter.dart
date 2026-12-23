import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/splash/feat_icon.dart';

/// 特性图标自绘（路径逐值取自 Figma 320:14204/14212/14227，
/// viewBox 22×22，描边 1.65 品牌深绿）。
class FeatIconPainter extends CustomPainter {
  const FeatIconPainter(this.icon);

  final FeatIcon icon;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 22;
    canvas.save();
    canvas.scale(scale);
    final stroke = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65;
    final fill = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.fill;
    switch (icon) {
      case FeatIcon.play:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(2.29167, 3.6665, 19.7083, 15.5832),
            const Radius.circular(2.29167),
          ),
          stroke,
        );
        final play = Path()
          ..moveTo(9.16667, 7.7915)
          ..lineTo(13.2917, 10.0832)
          ..lineTo(9.16667, 12.3748)
          ..close();
        canvas.drawPath(play, fill);
        canvas.drawLine(
          const Offset(7.33333, 18.7915),
          const Offset(14.6667, 18.7915),
          Paint()
            ..color = AppTokens.brandDeep
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.65
            ..strokeCap = StrokeCap.round,
        );
      case FeatIcon.extension:
        for (final rect in const [
          Rect.fromLTRB(2.75, 2.75, 9.625, 9.625),
          Rect.fromLTRB(2.75, 12.375, 9.625, 19.25),
          Rect.fromLTRB(12.375, 12.375, 19.25, 19.25),
        ]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(1.65)),
            stroke,
          );
        }
        final roundStroke = Paint()
          ..color = AppTokens.brandDeep
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.65
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          const Offset(15.8125, 2.75),
          const Offset(15.8125, 9.625),
          roundStroke,
        );
        canvas.drawLine(
          const Offset(12.375, 6.1875),
          const Offset(19.25, 6.1875),
          roundStroke,
        );
      case FeatIcon.download:
        final path = Path()
          ..moveTo(11, 3.2085)
          ..lineTo(11, 13.2918)
          ..moveTo(7.15, 9.90016)
          ..lineTo(11, 13.7502)
          ..lineTo(14.85, 9.90016)
          ..moveTo(4.125, 15.1252)
          ..lineTo(4.125, 17.1418)
          ..cubicTo(4.125, 17.5794, 4.29884, 17.9991, 4.60827, 18.3086)
          ..cubicTo(4.91771, 18.618, 5.33739, 18.7918, 5.775, 18.7918)
          ..lineTo(16.225, 18.7918)
          ..cubicTo(16.6626, 18.7918, 17.0823, 18.618, 17.3917, 18.3086)
          ..cubicTo(17.7012, 17.9991, 17.875, 17.5794, 17.875, 17.1418)
          ..lineTo(17.875, 15.1252);
        canvas.drawPath(
          path,
          Paint()
            ..color = AppTokens.brandDeep
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.65
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(FeatIconPainter oldDelegate) => oldDelegate.icon != icon;
}
