import 'package:material_ui/material_ui.dart';

/// 一条天体轨道参数：相对主环半径的比例、压扁系数、初始倾角、
/// 进动周期/方向，以及沿轨行星的周期/相位/颜色/大小。
class HaloOrbit {
  const HaloOrbit({
    required this.ratio,
    required this.flatten,
    required this.tilt,
    required this.precessionPeriod,
    required this.precessionDirection,
    required this.pitchAmp,
    required this.pitchPeriod,
    required this.planetPeriod,
    required this.planetPhase,
    required this.planetColor,
    required this.planetSize,
  });

  final double ratio;
  final double flatten;
  final double tilt;
  final double precessionPeriod;
  final double precessionDirection;

  /// 俯仰幅度与周期：轨道平面绕横向轴摇摆，改变压扁比例（3D 感）。
  final double pitchAmp;
  final double pitchPeriod;
  final double planetPeriod;
  final double planetPhase;
  final Color planetColor;
  final double planetSize;
}
