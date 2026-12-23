import 'package:material_ui/material_ui.dart';

import 'package:grain_video/features/onboarding/widgets/onboarding_metrics.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';

/// 欢迎屏双光斑背景：按设计稿 390×844 归一化铺满窗口，避免不同屏幕比例下裁边。
class OnboardingBackdropPainter extends CustomPainter {
  const OnboardingBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / onboardingDesignWidth;
    final sy = size.height / onboardingDesignHeight;
    canvas.drawRect(Offset.zero & size, Paint()..color = OnboardingPalette.bg);
    canvas.drawOval(
      Rect.fromLTWH(160 * sx, -110 * sy, 320 * sx, 270 * sy),
      Paint()..color = OnboardingPalette.blobTop.withValues(alpha: 0.9),
    );
    canvas.drawOval(
      Rect.fromLTWH(-130 * sx, 650 * sy, 300 * sx, 260 * sy),
      Paint()..color = OnboardingPalette.blobBottom.withValues(alpha: 0.72),
    );
  }

  @override
  bool shouldRepaint(OnboardingBackdropPainter oldDelegate) => false;
}

// ---------------------------------------------------------------------------
// 屏一：欢迎
// ---------------------------------------------------------------------------
