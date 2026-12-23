import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

/// 兜底循环填充（无真进度源时）：0.15→0.85 往返。
class LoopFill extends StatefulWidget {
  const LoopFill({super.key});

  @override
  State<LoopFill> createState() => _LoopFillState();
}

class _LoopFillState extends State<LoopFill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Container(
        decoration: BoxDecoration(
          color: AppTokens.splashTrack,
          borderRadius: BorderRadius.circular(2.5),
        ),
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: 0.15 + _controller.value * 0.7,
          child: Container(
            decoration: BoxDecoration(
              color: AppTokens.mint.primary,
              borderRadius: BorderRadius.circular(2.5),
            ),
          ),
        ),
      ),
    );
  }
}
