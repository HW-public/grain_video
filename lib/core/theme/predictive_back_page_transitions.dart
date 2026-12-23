import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/predictive_back_transition.dart';

export 'package:grain_video/core/theme/predictive_back_transition.dart';

/// Android 预测性返回转场：预测性返回手势期间当前页以卡片形式浮起
/// （线性跟手缩放至 0.94、顺滑动方向轻移 4% 屏宽、展开 24dp 圆角与柔和投影），
/// 底层页保持静止；松手后按 180ms 减速曲线从当前进度无缝收尾或回弹。
/// 非手势的压栈/出栈只做淡入淡出，不套用卡片缩放，也不驱动底层页移动。
///
/// 直接监听 [WidgetsBindingObserver] 的返回手势事件，避免不同 Flutter 版本下
/// 内置转场对手势进度与屏幕圆角读取不一致导致的效果缺失。
class AppPredictiveBackPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPredictiveBackPageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 240);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 200);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return PredictiveBackTransition(
      route: route,
      animation: animation,
      child: child,
    );
  }
}
