import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/splash/loop_fill.dart';

/// 启动页加载条：有真进度时平滑追赶（300ms 补间），
/// 无真进度（兜底/测试）退回 0→90% 循环动画。
class SplashBar extends StatelessWidget {
  const SplashBar({super.key, required this.progress});

  final ValueNotifier<double>? progress;

  @override
  Widget build(BuildContext context) {
    final notifier = progress;
    if (notifier != null) {
      return ValueListenableBuilder<double>(
        valueListenable: notifier,
        builder: (context, value, _) => TweenAnimationBuilder<double>(
          tween: Tween(end: value.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 300),
          builder: (context, v, _) => track(v),
        ),
      );
    }
    return const LoopFill();
  }

  Widget track(double fraction) {
    return Container(
      decoration: BoxDecoration(
        color: AppTokens.splashTrack,
        borderRadius: BorderRadius.circular(2.5),
      ),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: fraction,
        child: Container(
          decoration: BoxDecoration(
            color: AppTokens.mint.primary,
            borderRadius: BorderRadius.circular(2.5),
          ),
        ),
      ),
    );
  }
}
