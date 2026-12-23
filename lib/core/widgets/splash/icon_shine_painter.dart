import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 轻点图标：一道柔和的斜向高光从左上到右下扫过图标表面。
class IconShinePainter extends CustomPainter {
  IconShinePainter({required this.animation}) : super(repaint: animation);

  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    final progress = animation.value;
    if (progress <= 0 || progress >= 1) return;
    // 高光在 0.15→0.75 进度内扫过，之后淡出。
    final sweep = ((progress - 0.15) / 0.6).clamp(0.0, 1.0);
    if (sweep <= 0 || sweep >= 1) return;
    final eased = Curves.easeInOutCubic.transform(sweep);
    final alpha = math.sin(eased * math.pi) * 0.30;
    if (alpha <= 0.01) return;
    // 斜向高光带：从图标左侧外扫到右侧外。
    final bandWidth = size.width * 0.35;
    final centerX = size.width * (-0.35 + 1.7 * eased);
    final path = Path()
      ..moveTo(centerX - bandWidth, -size.height * 0.1)
      ..lineTo(centerX + bandWidth * 0.4, -size.height * 0.1)
      ..lineTo(centerX + bandWidth * 1.4, size.height * 1.1)
      ..lineTo(centerX - bandWidth * 0.1, size.height * 1.1)
      ..close();
    final paint = Paint()
      ..shader =
          LinearGradient(
            colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: alpha),
              Colors.white.withValues(alpha: 0),
            ],
            stops: const [0.25, 0.5, 0.75],
          ).createShader(
            Rect.fromLTWH(centerX - bandWidth, 0, bandWidth * 2.8, size.height),
          );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(IconShinePainter oldDelegate) =>
      oldDelegate.animation != animation;
}
