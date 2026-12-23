import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

/// 分区标题行（设计稿 4:31）：左主文字标题，右侧可选操作。
/// 字号字重为用户拍板（2026-11-20）：14/500，帧原值 16/700 偏大偏粗。
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.space4,
        AppTokens.space4,
        AppTokens.space4,
        11, // 帧规格：标题 → 卡间距 11。
      ),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const Spacer(),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
