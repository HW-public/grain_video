import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

/// 上传框：浅底 + 圆角虚线描边（Figma 320:15557：r10、虚线 5/4、1.5px #CBD8D1）。
class FeedbackDashedBoxPainter extends CustomPainter {
  const FeedbackDashedBoxPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(0.75, 0.75, size.width - 1.5, size.height - 1.5);
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(10));
    canvas.drawRRect(rrect, Paint()..color = AppTokens.feedbackUploadBg);
    final stroke = Paint()
      ..color = AppTokens.feedbackDashBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + 5, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), stroke);
        distance = end + 4;
      }
    }
  }

  @override
  bool shouldRepaint(FeedbackDashedBoxPainter oldDelegate) => false;
}
