import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/bullet.dart';

/// 第二/三屏标题、描述与两个勾选要点。
class CopyBlock extends StatelessWidget {
  const CopyBlock({
    super.key,
    required this.title,
    required this.desc,
    required this.bullet1,
    required this.bullet2,
  });

  final String title;
  final String desc;
  final String bullet1;
  final String bullet2;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          left: 16,
          top: 474,
          child: Text(
            title,
            maxLines: 1,
            softWrap: false,
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              height: 31 / 26,
              color: AppTokens.textPrimary,
            ),
          ),
        ),
        Positioned(
          left: 16,
          top: 516,
          width: 358,
          child: Text(
            desc,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w400,
              height: 18 / 12.5,
              color: AppTokens.textSecondary,
            ),
          ),
        ),
        Positioned(
          left: 16,
          top: 576,
          height: 18,
          child: Bullet(label: bullet1),
        ),
        Positioned(
          left: 200,
          top: 576,
          height: 18,
          child: Bullet(label: bullet2),
        ),
      ],
    );
  }
}
