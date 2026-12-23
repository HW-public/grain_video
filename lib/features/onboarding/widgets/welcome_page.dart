import 'package:material_ui/material_ui.dart';

import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/onboarding/widgets/chip_icon.dart';
import 'package:grain_video/features/onboarding/widgets/dashed_halo_painter.dart';
import 'package:grain_video/features/onboarding/widgets/feature_card.dart';
import 'package:grain_video/features/onboarding/widgets/feature_icon.dart';
import 'package:grain_video/features/onboarding/widgets/floating_chip.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_metrics.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';
import 'package:grain_video/features/onboarding/widgets/plus_spark_painter.dart';
import 'package:grain_video/features/onboarding/widgets/primary_button.dart';
import 'package:grain_video/features/onboarding/widgets/skip_button.dart';
import 'package:grain_video/features/onboarding/widgets/spark_painter.dart';

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key, required this.onSkip, required this.onNext});

  final VoidCallback onSkip;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final chips = <({String label, Color tile, Color icon, ChipIcon kind})>[
      (
        label: FlutterI18n.translate(context, 'onboarding.chipAnime'),
        tile: AppTokens.mint.primary,
        icon: AppTokens.textPrimary,
        kind: ChipIcon.play,
      ),
      (
        label: FlutterI18n.translate(context, 'onboarding.chipComic'),
        tile: OnboardingPalette.tileComic,
        icon: OnboardingPalette.iconComic,
        kind: ChipIcon.comic,
      ),
      (
        label: FlutterI18n.translate(context, 'onboarding.chipNovel'),
        tile: OnboardingPalette.tileNovel,
        icon: OnboardingPalette.iconNovel,
        kind: ChipIcon.novel,
      ),
      (
        label: FlutterI18n.translate(context, 'onboarding.chipMovie'),
        tile: OnboardingPalette.tileMovie,
        icon: OnboardingPalette.iconMovie,
        kind: ChipIcon.movie,
      ),
    ];
    const chipPositions = [
      Offset(22, 124),
      Offset(274, 150),
      Offset(20, 318),
      Offset(272, 344),
    ];
    final features = [
      (
        FeatureIcon.search,
        FlutterI18n.translate(context, 'onboarding.featAggregate'),
      ),
      (
        FeatureIcon.extension,
        FlutterI18n.translate(context, 'onboarding.featExtension'),
      ),
      (
        FeatureIcon.download,
        FlutterI18n.translate(context, 'onboarding.featOffline'),
      ),
    ];

    return Stack(
      children: [
        const Positioned(
          left: 48,
          top: 92,
          width: 294,
          height: 294,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: OnboardingPalette.haloOuter,
            ),
          ),
        ),
        const Positioned(
          left: 82,
          top: 126,
          width: 226,
          height: 226,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: OnboardingPalette.haloInner,
            ),
          ),
        ),
        const Positioned(
          left: 38,
          top: 82,
          width: 314,
          height: 314,
          child: IgnorePointer(
            child: CustomPaint(painter: DashedHaloPainter()),
          ),
        ),
        const Positioned(
          left: 326,
          top: 106,
          width: 18,
          height: 18,
          child: IgnorePointer(child: CustomPaint(painter: SparkPainter())),
        ),
        const Positioned(
          left: 62,
          top: 334,
          width: 14,
          height: 14,
          child: IgnorePointer(child: CustomPaint(painter: PlusSparkPainter())),
        ),
        Positioned(
          left: 70,
          top: 158,
          width: 8,
          height: 8,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTokens.mint.primary,
            ),
          ),
        ),
        Positioned(
          left: 330,
          top: 236,
          width: 6,
          height: 6,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTokens.brandDeep.withValues(alpha: 0.45),
            ),
          ),
        ),
        // 品牌图标：两层偏移底影 + 白卡 + 圆角图标投影。
        const Positioned(
          left: 127,
          top: 190,
          width: 136,
          height: 136,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color(0x0F1F9E6E),
              borderRadius: BorderRadius.all(Radius.circular(34)),
            ),
          ),
        ),
        const Positioned(
          left: 125,
          top: 181,
          width: 140,
          height: 140,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color(0x1A1F9E6E),
              borderRadius: BorderRadius.all(Radius.circular(34)),
            ),
          ),
        ),
        Positioned(
          left: 121,
          top: 168,
          width: 148,
          height: 148,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppTokens.surface,
              borderRadius: BorderRadius.all(Radius.circular(36)),
              border: Border.all(color: OnboardingPalette.cardBorder),
            ),
          ),
        ),
        Positioned(
          left: 139,
          top: 186,
          width: 112,
          height: 112,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(44),
              boxShadow: [
                BoxShadow(
                  color: AppTokens.mint.primarySoft.withValues(alpha: 0.3),
                  blurRadius: 32,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(44),
              child: Image.asset(
                'assets/brand/mint.png',
                width: 112,
                height: 112,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
        for (var i = 0; i < chips.length; i++)
          Positioned(
            left: chipPositions[i].dx,
            top: chipPositions[i].dy,
            child: FloatingChip(
              label: chips[i].label,
              tileColor: chips[i].tile,
              iconColor: chips[i].icon,
              icon: chips[i].kind,
            ),
          ),
        SkipButton(
          top: 29,
          width: 56,
          fontSize: 12.5,
          height: 15,
          onTap: onSkip,
        ),
        Positioned(
          left: 0,
          top: 452,
          width: onboardingDesignWidth,
          child: Text(
            FlutterI18n.translate(context, 'appTitle'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              height: 36 / 30,
              color: AppTokens.textPrimary,
            ),
          ),
        ),
        Positioned(
          left: 35,
          top: 504,
          width: 320,
          child: Text(
            FlutterI18n.translate(context, 'onboarding.s1Desc'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w400,
              height: 18 / 12.5,
              color: AppTokens.textSecondary,
            ),
          ),
        ),
        for (var i = 0; i < features.length; i++)
          Positioned(
            left: 16 + 124.0 * i,
            top: 572,
            child: FeatureCard(icon: features[i].$1, label: features[i].$2),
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
// 屏二：聚合搜索
// ---------------------------------------------------------------------------
