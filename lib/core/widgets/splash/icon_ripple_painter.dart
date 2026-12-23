import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

/// 轻点图标：沿图标圆角轮廓向外扩散的两圈水波纹。
/// 画在图标外侧（不裁剪），越往外越大、越淡，形成「水面荡开」的感觉。
class IconRipplePainter extends CustomPainter {
  IconRipplePainter({required this.animation}) : super(repaint: animation);

  final Animation<double> animation;

  static const double _radius = 44;
  static const int _rings = 2;

  @override
  void paint(Canvas canvas, Size size) {
    final progress = animation.value;
    if (progress <= 0 || progress >= 1) return;
    final center = size.center(Offset.zero);
    for (var i = 0; i < _rings; i++) {
      final ringProgress = (progress * 1.25 - i * 0.22).clamp(0.0, 1.0);
      if (ringProgress <= 0 || ringProgress >= 1) continue;
      final inflate = 2 + 16 * Curves.easeOutCubic.transform(ringProgress);
      final alpha = (1 - ringProgress) * (1 - progress) * 0.42;
      if (alpha <= 0.01) continue;
      final rect = Rect.fromCenter(
        center: center,
        width: size.width + inflate * 2,
        height: size.height + inflate * 2,
      );
      final rrect = RRect.fromRectAndRadius(
        rect,
        Radius.circular(_radius + inflate),
      );
      canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4 - 1.0 * ringProgress
          ..color = AppTokens.mint.primary.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(IconRipplePainter oldDelegate) =>
      oldDelegate.animation != animation;
}
