import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_metrics.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';

/// 底部轮播指示器：三屏共用一套「选中长条 24 + 未选圆点 6」样式，段间距恒为 6px。
/// 跟随 PageController 连续页码计算各段激活权重，宽度、横向位置与颜色随滑动连续过渡。
class CarouselIndicator extends StatelessWidget {
  const CarouselIndicator({super.key, required this.page});

  final double page;

  static const _gap = 6.0;
  static const _groupLeft = (onboardingDesignWidth - 48) / 2;
  static const _activeColor = AppTokens.brandDeep;
  static const _idleColor = OnboardingPalette.indicatorIdle;

  @override
  Widget build(BuildContext context) {
    final t = page.clamp(0.0, onboardingPageCount - 1.0);
    final widths = [
      for (var i = 0; i < onboardingPageCount; i++) 6 + 18 * _weight(i, t),
    ];
    // 三屏权重之和恒为 1，总宽恒为 48，整组始终居中且段间距均为 _gap。
    return Stack(
      children: [
        for (var i = 0; i < onboardingPageCount; i++)
          _segment(
            i,
            widths[i],
            left:
                _groupLeft +
                widths.take(i).fold(0.0, (sum, w) => sum + w + _gap),
            weight: _weight(i, t),
          ),
      ],
    );
  }

  static double _weight(int i, double t) => (1 - (t - i).abs()).clamp(0.0, 1.0);

  Widget _segment(
    int i,
    double width, {
    required double left,
    required double weight,
  }) {
    return Positioned(
      left: left,
      top: 806,
      width: width,
      height: 5,
      child: Container(
        key: ValueKey('onboarding-indicator-$i'),
        decoration: BoxDecoration(
          color: Color.lerp(_idleColor, _activeColor, weight),
          borderRadius: BorderRadius.circular(2.5),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 矢量图标绘制（坐标取自 Figma 导出路径）
// ---------------------------------------------------------------------------
