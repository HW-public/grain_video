import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

/// 22×22 圆形复选框：选中为品牌绿实心 + 白色对勾，未选为白底灰绿描边。
class CacheCheckPainter extends CustomPainter {
  const CacheCheckPainter({required this.checked});

  final bool checked;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    if (checked) {
      canvas.drawCircle(center, 8.7, Paint()..color = AppTokens.brandDeep);
      final path = Path()
        ..moveTo(center.dx - 3.6, center.dy + 0.2)
        ..lineTo(center.dx - 1.0, center.dy + 2.8)
        ..lineTo(center.dx + 3.8, center.dy - 2.6);
      canvas.drawPath(
        path,
        Paint()
          ..color = AppTokens.surface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    } else {
      canvas.drawCircle(center, 8.25, Paint()..color = AppTokens.surface);
      canvas.drawCircle(
        center,
        8.25,
        Paint()
          ..color = AppTokens.cacheCheckIdle
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(CacheCheckPainter oldDelegate) =>
      oldDelegate.checked != checked;
}
