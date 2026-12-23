import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

/// 外观页选中卡右上角 22×22 对勾圆标（Figma 320:11308）。
class SelectedCheckBadge extends StatelessWidget {
  const SelectedCheckBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      padding: const EdgeInsets.all(1.5),
      decoration: const BoxDecoration(
        color: AppTokens.surface,
        shape: BoxShape.circle,
      ),
      child: const DecoratedBox(
        decoration: BoxDecoration(
          color: AppTokens.brandDeep,
          shape: BoxShape.circle,
        ),
        child: Icon(Icons.check, size: 12, color: AppTokens.surface),
      ),
    );
  }
}
