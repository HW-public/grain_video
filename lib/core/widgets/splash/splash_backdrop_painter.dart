import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/splash/splash_metrics.dart';

/// 双光斑背景：按设计稿 390×844 归一化坐标铺满整个窗口（桌面/平板不裁边）。
///
/// 循环动效（基准 36s 无缝循环）：
/// - `blob-tr`（18s/圈）：绕中心小椭圆漂移 + 呼吸缩放，向右上轻推；
/// - `blob-bl`（12s/圈）：反向漂移 + 呼吸缩放，与右上光斑错相位。
/// 位移/缩放幅度都很小（光斑是背景氛围，不能抢前景内容）。
///
/// 交互：
/// - 轻点：按住的轻微收缩 + 松手弹性回弹 + 沿光斑椭圆轮廓向外扩散的
///   同色波纹 + 表面一道柔和高光斜扫；
/// - 按住拖动：光斑跟手偏移（夹在 ±120 设计像素内），松手缓动归位，
///   拖动期间不驱动天体系统。
class SplashBackdropPainter extends CustomPainter {
  SplashBackdropPainter(
    this.animation, {
    required this.blobBounce,
    required this.blobIndex,
    required this.blobDrag,
    required this.blobPress,
    required this.pulseTop,
    required this.pulseBottom,
    this.designSize = const Size(390, 844),
    this.blobTopRect = const Rect.fromLTWH(140, -160, 480, 390),
    this.blobBottomRect = const Rect.fromLTWH(-180, 660, 420, 345),
  }) : super(
         repaint: Listenable.merge([
           animation,
           blobBounce,
           blobIndex,
           blobDrag,
           blobPress,
           pulseTop,
           pulseBottom,
         ]),
       );

  final Animation<double> animation;
  final Animation<double> blobBounce;
  final ValueListenable<int> blobIndex;

  /// 按住光斑拖动时的位移（设计稿像素）。
  final ValueListenable<Offset> blobDrag;

  /// 光斑按住收缩进度（0→1）。
  final Animation<double> blobPress;

  /// 两枚光斑轻点后的波纹/高光进度（0→1）。
  final Animation<double> pulseTop;
  final Animation<double> pulseBottom;

  /// 设计画布尺寸与两枚光斑在该画布上的基准矩形（手机默认 390×844 稿，
  /// 平板传入 iPad 横/竖屏稿对应值）。
  final Size designSize;
  final Rect blobTopRect;
  final Rect blobBottomRect;

  /// 点击某光斑时的弹跳缩放：elasticOut 回弹，幅度轻微。
  double _bounceScale(int index) {
    if (blobIndex.value != index) return 1.0;
    final b = blobBounce.value;
    if (b <= 0 || b >= 1) return 1.0;
    return 1.0 + 0.055 * (Curves.elasticOut.transform(b) - 1);
  }

  void _paintBlob(
    Canvas canvas,
    double sx,
    double sy,
    Rect designRect,
    Color color, {
    required double dx,
    required double dy,
    required double scale,
    required double rotation,
    required Offset drag,
    required double press,
    required Animation<double> pulse,
  }) {
    final rect = Rect.fromLTWH(
      designRect.left * sx,
      designRect.top * sy,
      designRect.width * sx,
      designRect.height * sy,
    );
    final center = rect.center;
    final centerX = center.dx + (dx + drag.dx) * sx;
    final centerY = center.dy + (dy + drag.dy) * sy;
    canvas.save();
    canvas.translate(centerX, centerY);
    canvas.rotate(rotation);

    // 光斑本体（按住时轻微收缩）。
    canvas.save();
    canvas.scale(scale * (1 - 0.025 * press));
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: rect.width,
        height: rect.height,
      ),
      Paint()..color = color,
    );
    canvas.restore();

    // 轻点波纹：沿光斑椭圆轮廓向外扩散两圈，越往外越大越淡。
    final p = pulse.value;
    if (p > 0 && p < 1) {
      for (var i = 0; i < 2; i++) {
        final ringProgress = (p * 1.2 - i * 0.24).clamp(0.0, 1.0);
        if (ringProgress <= 0 || ringProgress >= 1) continue;
        final inflate = 1 + 34 * Curves.easeOutCubic.transform(ringProgress);
        final alpha = (1 - ringProgress) * (1 - p) * 0.55;
        if (alpha <= 0.005) continue;
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: rect.width * scale + inflate * 2,
            height: rect.height * scale + inflate * 2,
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6 - 1.2 * ringProgress
            ..color = AppTokens.mint.primary.withValues(alpha: alpha),
        );
      }
      // 表面高光：一道柔和斜向亮带从左上扫到右下（叠在光斑内）。
      final sweep = ((p - 0.12) / 0.62).clamp(0.0, 1.0);
      if (sweep > 0 && sweep < 1) {
        final eased = Curves.easeInOutCubic.transform(sweep);
        final shineAlpha = math.sin(eased * math.pi) * 0.22;
        if (shineAlpha > 0.005) {
          final w = rect.width * scale;
          final h = rect.height * scale;
          canvas.save();
          canvas.clipPath(
            Path()..addOval(
              Rect.fromCenter(center: Offset.zero, width: w, height: h),
            ),
          );
          final bandWidth = w * 0.32;
          final bandCenter = w * (-0.55 + 2.1 * eased);
          final path = Path()
            ..moveTo(bandCenter - bandWidth, -h * 0.55)
            ..lineTo(bandCenter + bandWidth * 0.35, -h * 0.55)
            ..lineTo(bandCenter + bandWidth * 1.35, h * 0.55)
            ..lineTo(bandCenter - bandWidth * 0.05, h * 0.55)
            ..close();
          canvas.drawPath(
            path,
            Paint()
              ..shader =
                  LinearGradient(
                    colors: [
                      Colors.white.withValues(alpha: 0),
                      Colors.white.withValues(alpha: shineAlpha),
                      Colors.white.withValues(alpha: 0),
                    ],
                    stops: const [0.2, 0.5, 0.8],
                  ).createShader(
                    Rect.fromLTWH(
                      bandCenter - bandWidth,
                      -h * 0.55,
                      bandWidth * 2.4,
                      h * 1.1,
                    ),
                  ),
          );
          canvas.restore();
        }
      }
    }

    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value * splashCycleSeconds;
    final sx = size.width / designSize.width;
    final sy = size.height / designSize.height;
    final drag = blobDrag.value;
    final press = blobPress.value;

    // 右上光斑：18s 一圈。
    const topPeriod = 18.0;
    final topPhase = 2 * math.pi * (t / topPeriod);
    _paintBlob(
      canvas,
      sx,
      sy,
      blobTopRect,
      AppTokens.splashBlobTop,
      dx: 14 * math.cos(topPhase),
      dy: 9 * math.sin(topPhase),
      scale: (1 + 0.035 * math.sin(topPhase + math.pi / 4)) * _bounceScale(0),
      rotation: 0.02 * math.sin(topPhase),
      drag: blobIndex.value == 0 ? drag : Offset.zero,
      press: blobIndex.value == 0 ? press : 0,
      pulse: pulseTop,
    );

    // 左下光斑：12s 一圈，反向漂移。
    const bottomPeriod = 12.0;
    final bottomPhase = -2 * math.pi * (t / bottomPeriod);
    _paintBlob(
      canvas,
      sx,
      sy,
      blobBottomRect,
      AppTokens.splashBlobBottom,
      dx: 12 * math.cos(bottomPhase),
      dy: 11 * math.sin(bottomPhase),
      scale:
          (1 + 0.045 * math.sin(bottomPhase + math.pi / 3)) * _bounceScale(1),
      rotation: 0.02 * math.sin(bottomPhase),
      drag: blobIndex.value == 1 ? drag : Offset.zero,
      press: blobIndex.value == 1 ? press : 0,
      pulse: pulseBottom,
    );
  }

  @override
  bool shouldRepaint(SplashBackdropPainter oldDelegate) =>
      oldDelegate.animation != animation ||
      oldDelegate.blobBounce != blobBounce ||
      oldDelegate.blobIndex != blobIndex ||
      oldDelegate.blobDrag != blobDrag ||
      oldDelegate.blobPress != blobPress ||
      oldDelegate.pulseTop != pulseTop ||
      oldDelegate.pulseBottom != pulseBottom ||
      oldDelegate.designSize != designSize ||
      oldDelegate.blobTopRect != blobTopRect ||
      oldDelegate.blobBottomRect != blobBottomRect;
}
