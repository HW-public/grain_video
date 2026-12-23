import 'package:material_ui/material_ui.dart';

import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/art_panel.dart';
import 'package:grain_video/features/onboarding/widgets/copy_block.dart';
import 'package:grain_video/features/onboarding/widgets/primary_button.dart';
import 'package:grain_video/features/onboarding/widgets/repo_row.dart';
import 'package:grain_video/features/onboarding/widgets/skip_button.dart';

class OnboardingExtensionsPage extends StatelessWidget {
  const OnboardingExtensionsPage({
    super.key,
    required this.onSkip,
    required this.onStart,
  });

  final VoidCallback onSkip;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final rows = [
      (
        FlutterI18n.translate(context, 'onboarding.demoSourceSakura'),
        FlutterI18n.translate(context, 'onboarding.demoMetaSakura'),
        true,
      ),
      (
        FlutterI18n.translate(context, 'onboarding.demoSourceComic'),
        FlutterI18n.translate(context, 'onboarding.demoMetaComic'),
        true,
      ),
      (
        FlutterI18n.translate(context, 'onboarding.demoSourceBookshelf'),
        FlutterI18n.translate(context, 'onboarding.demoMetaBookshelf'),
        true,
      ),
      (
        FlutterI18n.translate(context, 'onboarding.demoRowAge'),
        FlutterI18n.translate(context, 'onboarding.demoMetaAge'),
        false,
      ),
    ];

    return Stack(
      children: [
        const ArtPanel(),
        Positioned(
          left: 40,
          top: 98,
          child: Text(
            FlutterI18n.translate(context, 'onboarding.demoRepoTitle'),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              height: 19 / 16,
              color: AppTokens.textPrimary,
            ),
          ),
        ),
        Positioned(
          left: 226,
          top: 100,
          width: 126,
          child: Text(
            FlutterI18n.translate(context, 'onboarding.demoRepoCount'),
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              height: 15 / 12,
              color: AppTokens.textTertiary,
            ),
          ),
        ),
        for (var i = 0; i < rows.length; i++)
          Positioned(
            left: 38,
            top: 128 + 64.0 * i,
            child: RepoRow(
              name: rows[i].$1,
              meta: rows[i].$2,
              installed: rows[i].$3,
              installedLabel: FlutterI18n.translate(
                context,
                'onboarding.demoInstalled',
              ),
              installLabel: FlutterI18n.translate(
                context,
                'onboarding.demoInstall',
              ),
            ),
          ),
        SkipButton(top: 31, width: 60, fontSize: 14, height: 17, onTap: onSkip),
        CopyBlock(
          title: FlutterI18n.translate(context, 'onboarding.s3Title'),
          desc: FlutterI18n.translate(context, 'onboarding.s3Desc'),
          bullet1: FlutterI18n.translate(context, 'onboarding.s3Bullet1'),
          bullet2: FlutterI18n.translate(context, 'onboarding.s3Bullet2'),
        ),
        Positioned(
          left: 65,
          top: 704,
          width: 260,
          height: 48,
          child: PrimaryButton(
            label: FlutterI18n.translate(context, 'onboarding.finish'),
            fontSize: 16,
            lineHeight: 19,
            radius: 27,
            onTap: onStart,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 通用子组件
// ---------------------------------------------------------------------------
