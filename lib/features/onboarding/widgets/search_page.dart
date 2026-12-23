import 'package:material_ui/material_ui.dart';

import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/art_panel.dart';
import 'package:grain_video/features/onboarding/widgets/copy_block.dart';
import 'package:grain_video/features/onboarding/widgets/demo_tab.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';
import 'package:grain_video/features/onboarding/widgets/primary_button.dart';
import 'package:grain_video/features/onboarding/widgets/search_input_icon_painter.dart';
import 'package:grain_video/features/onboarding/widgets/search_result_card.dart';
import 'package:grain_video/features/onboarding/widgets/skip_button.dart';

class OnboardingSearchPage extends StatelessWidget {
  const OnboardingSearchPage({
    super.key,
    required this.onSkip,
    required this.onNext,
  });

  final VoidCallback onSkip;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final tabs = [
      FlutterI18n.translate(context, 'onboarding.demoTabAll'),
      FlutterI18n.translate(context, 'onboarding.demoSourceSakura'),
      FlutterI18n.translate(context, 'onboarding.demoSourceComic'),
      FlutterI18n.translate(context, 'onboarding.demoSourceBookshelf'),
    ];
    final results = [
      (
        FlutterI18n.translate(context, 'onboarding.demoTitleFrieren'),
        FlutterI18n.translate(context, 'onboarding.demoSourceSakura'),
        OnboardingPalette.cover1,
      ),
      (
        FlutterI18n.translate(context, 'onboarding.demoTitleBlueLock'),
        FlutterI18n.translate(context, 'onboarding.demoSourceComic'),
        OnboardingPalette.cover2,
      ),
      (
        FlutterI18n.translate(context, 'onboarding.demoTitleOnePiece'),
        FlutterI18n.translate(context, 'onboarding.demoSourceBookshelf'),
        OnboardingPalette.cover3,
      ),
      (
        FlutterI18n.translate(context, 'onboarding.demoTitleDungeon'),
        FlutterI18n.translate(context, 'onboarding.demoSourceSakura'),
        OnboardingPalette.cover4,
      ),
    ];
    const cardPositions = [
      Offset(40, 184),
      Offset(198, 184),
      Offset(40, 284),
      Offset(198, 284),
    ];

    return Stack(
      children: [
        const ArtPanel(),
        // 搜索条。
        Positioned(
          left: 40,
          top: 98,
          width: 310,
          height: 36,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: OnboardingPalette.bg,
              borderRadius: BorderRadius.all(Radius.circular(22)),
              border: Border.all(color: AppTokens.mint.primary, width: 1.5),
            ),
          ),
        ),
        const Positioned(
          left: 52,
          top: 107,
          width: 18,
          height: 18,
          child: IgnorePointer(
            child: CustomPaint(painter: SearchInputIconPainter()),
          ),
        ),
        Positioned(
          left: 78,
          top: 107,
          width: 42,
          child: Text(
            FlutterI18n.translate(context, 'onboarding.demoQuery'),
            maxLines: 1,
            softWrap: false,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              height: 17 / 14,
              color: AppTokens.textPrimary,
            ),
          ),
        ),
        const Positioned(
          left: 104,
          top: 106,
          width: 2,
          height: 20,
          child: ColoredBox(color: AppTokens.brandDeep),
        ),
        for (var i = 0; i < tabs.length; i++)
          Positioned(
            left: 40 + 74.0 * i,
            top: 144,
            width: 66,
            height: 26,
            child: DemoTab(label: tabs[i], selected: i == 0),
          ),
        for (var i = 0; i < results.length; i++)
          Positioned(
            left: cardPositions[i].dx,
            top: cardPositions[i].dy,
            child: SearchResultCard(
              title: results[i].$1,
              source: results[i].$2,
              coverColor: results[i].$3,
            ),
          ),
        SkipButton(top: 31, width: 60, fontSize: 14, height: 17, onTap: onSkip),
        CopyBlock(
          title: FlutterI18n.translate(context, 'onboarding.s2Title'),
          desc: FlutterI18n.translate(context, 'onboarding.s2Desc'),
          bullet1: FlutterI18n.translate(context, 'onboarding.s2Bullet1'),
          bullet2: FlutterI18n.translate(context, 'onboarding.s2Bullet2'),
        ),
        Positioned(
          left: 65,
          top: 704,
          width: 260,
          height: 48,
          child: PrimaryButton(
            label: FlutterI18n.translate(context, 'onboarding.next'),
            fontSize: 16,
            lineHeight: 19,
            radius: 27,
            onTap: onNext,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 屏三：扩展生态
// ---------------------------------------------------------------------------
