import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 环形占比图画笔：按 share 依次画弧（段间留间隙），剩余留轨道色。
class CacheDonutPainter extends CustomPainter {
  const CacheDonutPainter({required this.shares, required this.trackColor});

  final List<({double share, Color color})> shares;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    const stroke = 10.0;
    final radius = (size.shortestSide - stroke) / 2 - 7;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (shares.isEmpty) return;

    var start = -math.pi / 2;
    final gap = shares.length > 1 ? 0.035 : 0.0;
    for (final segment in shares) {
      final sweep = math.max(0.0, 2 * math.pi * segment.share - gap);
      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        Paint()
          ..color = segment.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      start += 2 * math.pi * segment.share;
    }
  }

  @override
  bool shouldRepaint(CacheDonutPainter oldDelegate) =>
      oldDelegate.shares != shares || oldDelegate.trackColor != trackColor;
}
