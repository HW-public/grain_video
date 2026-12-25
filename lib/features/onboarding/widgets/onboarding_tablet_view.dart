import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/sprout_logo.dart';
import 'package:grain_video/features/onboarding/widgets/chip_icon.dart';
import 'package:grain_video/features/onboarding/widgets/chip_icon_painter.dart';
import 'package:grain_video/features/onboarding/widgets/dashed_halo_painter.dart';
import 'package:grain_video/features/onboarding/widgets/extension_grid_painter.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';

/// iPad 首次引导（Figma 314:3617~3622 三屏横竖屏）：
/// 横屏 1194×834 左右分栏、竖屏 834×1194 上下排布；共享 PageController
/// 与首启完成回调。原生 iPad 画布尺寸下按 1:1 精确坐标渲染，较小窗口
/// 等比缩放不溢出。
class OnboardingTabletView extends StatelessWidget {
  const OnboardingTabletView({
    super.key,
    required this.pager,
    required this.index,
    required this.onPageChanged,
    required this.onSkip,
    required this.onNext,
    required this.onFinish,
  });

  final PageController pager;
  final int index;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onSkip;
  final VoidCallback onNext;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.sizeOf(context).width >= MediaQuery.sizeOf(context).height;
    final canvasW = landscape ? 1194.0 : 834.0;
    final canvasH = landscape ? 834.0 : 1194.0;
    final blobTr = landscape
        ? const Rect.fromLTWH(760, -190, 620, 500)
        : const Rect.fromLTWH(420, -170, 620, 500);
    final blobBl = landscape
        ? const Rect.fromLTWH(-200, 620, 520, 440)
        : const Rect.fromLTWH(-220, 880, 540, 460);
    final haloOuter = landscape
        ? const Rect.fromLTWH(110, 190, 420, 420)
        : const Rect.fromLTWH(207, 86, 420, 420);
    final haloInner = landscape
        ? const Rect.fromLTWH(158, 238, 324, 324)
        : const Rect.fromLTWH(255, 134, 324, 324);
    final haloRing = landscape
        ? const Rect.fromLTWH(94, 174, 452, 452)
        : const Rect.fromLTWH(191, 70, 452, 452);
    final dot1 = landscape ? const Offset(128, 220) : const Offset(221, 168);
    final dot2 = landscape ? const Offset(510, 470) : const Offset(611, 350);

    return ColoredBox(
      color: OnboardingPalette.bg,
      child: Center(
        child: FittedBox(
          fit: BoxFit.contain,
          child: MediaQuery.withNoTextScaling(
            child: SizedBox(
              width: canvasW,
              height: canvasH,
              child: Stack(
                children: [
                  Positioned.fromRect(
                    rect: blobTr,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: OnboardingPalette.blobTop,
                      ),
                    ),
                  ),
                  Positioned.fromRect(
                    rect: blobBl,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: OnboardingPalette.blobBottom,
                      ),
                    ),
                  ),
                  Positioned.fromRect(
                    rect: haloOuter,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: OnboardingPalette.haloOuter,
                      ),
                    ),
                  ),
                  Positioned.fromRect(
                    rect: haloInner,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: OnboardingPalette.haloInner,
                      ),
                    ),
                  ),
                  Positioned.fromRect(
                    rect: haloRing,
                    child: const IgnorePointer(
                      child: CustomPaint(painter: DashedHaloPainter()),
                    ),
                  ),
                  Positioned(
                    left: dot1.dx,
                    top: dot1.dy,
                    width: 10,
                    height: 10,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppTokens.mint.primary,
                      ),
                    ),
                  ),
                  Positioned(
                    left: dot2.dx,
                    top: dot2.dy,
                    width: 8,
                    height: 8,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppTokens.brandDeep,
                      ),
                    ),
                  ),
                  // 三屏插画与文案滑动切换。
                  Positioned.fill(
                    child: PageView(
                      controller: pager,
                      onPageChanged: onPageChanged,
                      children: [
                        for (var i = 0; i < 3; i++)
                          _TabletSlide(
                            pageIndex: i,
                            landscape: landscape,
                            onNext: onNext,
                            onFinish: onFinish,
                          ),
                      ],
                    ),
                  ),
                  // 顶栏固定在画布上，不随翻页滚动。
                  Positioned(
                    left: landscape ? 48 : 32,
                    top: landscape ? 34 : 38,
                    width: 26,
                    height: 26,
                    child: const Center(child: SproutLogo(size: Size(26, 22))),
                  ),
                  Positioned(
                    left: landscape ? 84 : 68,
                    top: landscape ? 39 : 43,
                    width: 120,
                    height: 18,
                    child: Text(
                      FlutterI18n.translate(context, 'appTitle'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 18 / 15,
                        color: AppTokens.brandDeep,
                      ),
                    ),
                  ),
                  Positioned(
                    left: landscape ? 1090 : 730,
                    top: landscape ? 39 : 43,
                    width: 72,
                    height: 17,
                    child: GestureDetector(
                      key: const ValueKey('ob-tablet-skip'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onSkip,
                      child: Text(
                        FlutterI18n.translate(context, 'onboarding.skip'),
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 17 / 14,
                          color: Color(0xFF9C93A1),
                        ),
                      ),
                    ),
                  ),
                  // 底部进度条（随 PageView 滑动连续过渡）。
                  Positioned(
                    key: const ValueKey('ob-tablet-progress'),
                    left: landscape ? 668 : 0,
                    right: landscape ? null : 0,
                    top: landscape ? 746 : 1104,
                    height: 16,
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: pager,
                        builder: (context, _) {
                          final page =
                              pager.hasClients &&
                                  pager.position.hasContentDimensions
                              ? (pager.page ?? index.toDouble())
                              : index.toDouble();
                          final clamped = page.clamp(0.0, 2.0);
                          const idleW = 8.0;
                          final activeWidths = [
                            landscape ? 40.0 : 32.0,
                            32.0,
                            32.0,
                          ];
                          final widths = [
                            for (var i = 0; i < 3; i++)
                              idleW +
                                  (activeWidths[i] - idleW) *
                                      (1 - (clamped - i).abs()).clamp(0.0, 1.0),
                          ];
                          final bars = Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (var i = 0; i < 3; i++) ...[
                                if (i > 0) const SizedBox(width: 8),
                                Padding(
                                  padding: EdgeInsets.only(
                                    top: landscape ? 6 : 0,
                                  ),
                                  child: Container(
                                    width: widths[i],
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: widths[i] > 20
                                          ? AppTokens.brandDeep
                                          : OnboardingPalette.indicatorIdle,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          );
                          if (!landscape) {
                            return Align(
                              alignment: Alignment.topCenter,
                              child: bars,
                            );
                          }
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              bars,
                              Padding(
                                padding: const EdgeInsets.only(left: 16),
                                child: Text(
                                  '${index + 1} / 3',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    height: 15 / 12,
                                    color: Color(0xFF9C93A1),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabletSlide extends StatelessWidget {
  const _TabletSlide({
    required this.pageIndex,
    required this.landscape,
    required this.onNext,
    required this.onFinish,
  });

  final int pageIndex;
  final bool landscape;
  final VoidCallback onNext;
  final VoidCallback onFinish;

  String _titleKey() => switch (pageIndex) {
    0 => 'appTitle',
    1 => 'onboarding.s2Title',
    _ => 'onboarding.s3Title',
  };

  String _descKey() => switch (pageIndex) {
    0 => 'onboarding.s1Desc',
    1 => 'onboarding.s2DescTablet',
    _ => 'onboarding.s3DescTablet',
  };

  String _stepKey() => switch (pageIndex) {
    0 => 'onboarding.step1',
    1 => 'onboarding.step2',
    _ => 'onboarding.step3',
  };

  String _ctaKey() => switch (pageIndex) {
    0 => 'onboarding.ctaStart',
    1 => 'onboarding.next',
    _ => 'onboarding.finish',
  };

  List<(IconData, String, String)> _features() => switch (pageIndex) {
    0 => const [
      (Icons.search, 'onboarding.featAggregate', 'splash.featAggregateSub'),
      (Icons.extension, 'onboarding.featExtension', 'splash.featExtensionSub'),
      (
        Icons.download_outlined,
        'onboarding.featOffline',
        'splash.featOfflineSub',
      ),
    ],
    1 => const [
      (Icons.search, 'onboarding.featAggregate', 'onboarding.featSearchSub'),
      (Icons.merge_type, 'onboarding.featDedupe', 'onboarding.featDedupeSub'),
      (Icons.bolt, 'onboarding.featKeyword', 'onboarding.featKeywordSub'),
    ],
    _ => const [
      (
        Icons.grid_view_rounded,
        'onboarding.featRepo',
        'onboarding.featRepoSub',
      ),
      (
        Icons.toggle_on_outlined,
        'onboarding.featToggle',
        'onboarding.featToggleSub',
      ),
      (Icons.layers_outlined, 'onboarding.featOpen', 'onboarding.featOpenSub'),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final onPrimary = pageIndex == 2 ? onFinish : onNext;
    final features = _features();
    return Stack(
      children: [
        if (pageIndex == 0)
          _WelcomeArt(landscape: landscape)
        else if (pageIndex == 1)
          _SearchArt(landscape: landscape)
        else
          _ExtArt(landscape: landscape),
        // 内容区。
        if (landscape) ...[
          Positioned(
            left: 668,
            top: 148,
            width: 156,
            height: 32,
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFD5F5E7),
                borderRadius: BorderRadius.circular(16),
              ),
              alignment: Alignment.center,
              child: Text(
                FlutterI18n.translate(context, _stepKey()),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  height: 15 / 12.5,
                  color: AppTokens.brandDeep,
                ),
              ),
            ),
          ),
          Positioned(
            left: 668,
            top: 196,
            width: 478,
            height: 46,
            child: Text(
              FlutterI18n.translate(context, _titleKey()),
              key: const ValueKey('ob-tablet-title'),
              style: const TextStyle(
                fontSize: 38,
                fontWeight: FontWeight.w700,
                height: 46 / 38,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Positioned(
            left: 668,
            top: 262,
            width: 478,
            height: 38,
            child: Text(
              FlutterI18n.translate(context, _descKey()),
              style: const TextStyle(
                fontSize: 14.5,
                height: 18 / 14.5,
                color: AppTokens.textSecondary,
              ),
            ),
          ),
          for (var i = 0; i < 3; i++)
            Positioned(
              left: 668,
              top: 356 + i * 82.0,
              width: 478,
              height: 70,
              child: _FeatureCardRow(
                icon: features[i].$1,
                title: FlutterI18n.translate(context, features[i].$2),
                sub: FlutterI18n.translate(context, features[i].$3),
                landscape: true,
              ),
            ),
          Positioned(
            left: 668,
            top: 636,
            width: 380,
            height: 56,
            child: _CtaButton(label: _ctaKey(), onTap: onPrimary),
          ),
          Positioned(
            left: 668,
            top: 710,
            width: 380,
            height: 16,
            child: _PeekLink(onTap: onFinish),
          ),
        ] else ...[
          Positioned(
            left: 339,
            top: 542,
            width: 156,
            height: 32,
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFD5F5E7),
                borderRadius: BorderRadius.circular(16),
              ),
              alignment: Alignment.center,
              child: Text(
                FlutterI18n.translate(context, _stepKey()),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  height: 15 / 12.5,
                  color: AppTokens.brandDeep,
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 590,
            width: 834,
            height: 46,
            child: Text(
              FlutterI18n.translate(context, _titleKey()),
              key: const ValueKey('ob-tablet-title'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 38,
                fontWeight: FontWeight.w700,
                height: 46 / 38,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 649,
            width: 834,
            height: 38,
            child: Text(
              FlutterI18n.translate(context, _descKey()),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14.5,
                height: 18 / 14.5,
                color: AppTokens.textSecondary,
              ),
            ),
          ),
          for (var i = 0; i < 3; i++)
            Positioned(
              left: 50 + i * 252.0,
              top: 728,
              width: 230,
              height: 104,
              child: _FeatureCardRow(
                icon: features[i].$1,
                title: FlutterI18n.translate(context, features[i].$2),
                sub: FlutterI18n.translate(context, features[i].$3),
                landscape: false,
              ),
            ),
          Positioned(
            left: 227,
            top: 956,
            width: 380,
            height: 56,
            child: _CtaButton(label: _ctaKey(), onTap: onPrimary),
          ),
          Positioned(
            left: 0,
            top: 1030,
            width: 834,
            height: 16,
            child: _PeekLink(onTap: onFinish),
          ),
        ],
      ],
    );
  }
}

class _CtaButton extends StatelessWidget {
  const _CtaButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey('ob-tablet-cta'),
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: AppTokens.mint.primary,
          borderRadius: BorderRadius.circular(28),
        ),
        alignment: Alignment.center,
        child: Text(
          FlutterI18n.translate(context, label),
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            height: 19 / 16,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _PeekLink extends StatelessWidget {
  const _PeekLink({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey('ob-tablet-peek'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Text(
        FlutterI18n.translate(context, 'onboarding.ctaPeek'),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 13.5,
          height: 16 / 13.5,
          color: Color(0xFF9C93A1),
        ),
      ),
    );
  }
}

class _FeatureCardRow extends StatelessWidget {
  const _FeatureCardRow({
    required this.icon,
    required this.title,
    required this.sub,
    required this.landscape,
  });

  final IconData icon;
  final String title;
  final String sub;
  final bool landscape;

  @override
  Widget build(BuildContext context) {
    final iconSize = landscape ? 40.0 : 36.0;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 16,
            top: landscape ? 15 : 16,
            width: iconSize,
            height: iconSize,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFE5F8EF),
              ),
              child: Icon(
                icon,
                size: landscape ? 20 : 19,
                color: AppTokens.brandDeep,
              ),
            ),
          ),
          Positioned(
            left: landscape ? 70 : 16,
            right: 12,
            top: landscape ? 16 : 66,
            height: landscape ? 17 : 15,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: landscape ? 14 : 13.5,
                fontWeight: FontWeight.w600,
                height: 1.2,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Positioned(
            left: landscape ? 70 : 16,
            right: 10,
            top: landscape ? 38 : 84,
            height: 14,
            child: Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: landscape ? 11.5 : 11,
                height: 14 / 11,
                color: const Color(0xFF9C93A1),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WelcomeArt extends StatelessWidget {
  const _WelcomeArt({required this.landscape});

  final bool landscape;

  @override
  Widget build(BuildContext context) {
    final chips = <(String, Color, Color, ChipIcon)>[
      (
        'onboarding.chipAnime',
        AppTokens.mint.primary,
        AppTokens.textPrimary,
        ChipIcon.play,
      ),
      (
        'onboarding.chipComic',
        OnboardingPalette.tileComic,
        OnboardingPalette.iconComic,
        ChipIcon.comic,
      ),
      (
        'onboarding.chipNovel',
        OnboardingPalette.tileNovel,
        OnboardingPalette.iconNovel,
        ChipIcon.novel,
      ),
      (
        'onboarding.chipMovie',
        OnboardingPalette.tileMovie,
        OnboardingPalette.iconMovie,
        ChipIcon.movie,
      ),
    ];
    final positions = landscape
        ? const [
            Offset(44, 230),
            Offset(492, 262),
            Offset(48, 456),
            Offset(486, 486),
          ]
        : const [
            Offset(118, 188),
            Offset(604, 216),
            Offset(106, 372),
            Offset(596, 400),
          ];
    final cardLeft = landscape ? 216.0 : 313.0;
    final cardTop = landscape ? 296.0 : 192.0;

    return Stack(
      children: [
        Positioned(
          left: cardLeft + 5,
          top: cardTop + 14,
          width: 208,
          height: 208,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0x0A1F9E6E),
              borderRadius: BorderRadius.circular(50),
            ),
          ),
        ),
        Positioned(
          left: cardLeft + 3,
          top: cardTop + 9,
          width: 208,
          height: 208,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0x121F9E6E),
              borderRadius: BorderRadius.circular(50),
            ),
          ),
        ),
        Positioned(
          left: cardLeft,
          top: cardTop,
          width: 208,
          height: 208,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(52),
            ),
          ),
        ),
        Positioned(
          left: cardLeft + 24,
          top: cardTop + 24,
          width: 160,
          height: 160,
          child: Container(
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
                width: 160,
                height: 160,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
        for (var i = 0; i < 4; i++)
          Positioned(
            left: positions[i].dx,
            top: positions[i].dy,
            width: 112,
            height: 46,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(23),
                border: Border.all(color: OnboardingPalette.cardBorder),
                boxShadow: [
                  BoxShadow(
                    color: OnboardingPalette.chipShadow.withValues(alpha: 0.07),
                    offset: const Offset(0, 5),
                    blurRadius: 6,
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 8,
                    top: 8,
                    width: 30,
                    height: 30,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: chips[i].$2,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Center(
                        child: CustomPaint(
                          size: const Size.square(15),
                          painter: ChipIconPainter(chips[i].$4, chips[i].$3),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 46,
                    top: 15,
                    child: Text(
                      FlutterI18n.translate(context, chips[i].$1),
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        height: 15 / 13.5,
                        color: AppTokens.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SearchArt extends StatelessWidget {
  const _SearchArt({required this.landscape});

  final bool landscape;

  @override
  Widget build(BuildContext context) {
    final winLeft = landscape ? 130.0 : 177.0;
    final winTop = landscape ? 236.0 : 122.0;
    final winW = landscape ? 400.0 : 480.0;
    final winH = landscape ? 330.0 : 350.0;
    final barLeft = landscape ? 16.0 : 20.0;
    final barTop = landscape ? 16.0 : 20.0;
    final barW = landscape ? 368.0 : 440.0;
    final barH = landscape ? 38.0 : 42.0;
    final tabW = landscape
        ? const [50.0, 64.0, 64.0, 64.0]
        : const [58.0, 74.0, 74.0, 74.0];
    final tabGap = landscape ? 6.0 : 8.0;
    final tabH = landscape ? 26.0 : 28.0;
    final tabKeys = [
      'onboarding.demoTabAll',
      'onboarding.demoSourceSakura',
      'onboarding.demoSourceStar',
      'onboarding.demoSourceCinema',
    ];
    final sourceLabels = [
      FlutterI18n.translate(context, 'onboarding.demoSourceSakura'),
      FlutterI18n.translate(context, 'onboarding.demoSourceStar'),
      FlutterI18n.translate(context, 'onboarding.demoSourceCinema'),
      FlutterI18n.translate(context, 'onboarding.demoSourceSakura'),
    ];
    final results = [
      ('onboarding.demoTitleFrieren', OnboardingPalette.cover1),
      ('onboarding.demoTitleBlueLock', OnboardingPalette.cover2),
      ('onboarding.demoTitleOnePiece', OnboardingPalette.cover3),
      ('onboarding.demoTitleDungeon', OnboardingPalette.cover4),
    ];
    final cardW = landscape ? 178.0 : 214.0;
    final cardH = landscape ? 88.0 : 96.0;
    final cardOffsets = landscape
        ? const [
            Offset(16, 106),
            Offset(206, 106),
            Offset(16, 204),
            Offset(206, 204),
          ]
        : const [
            Offset(20, 118),
            Offset(246, 118),
            Offset(20, 226),
            Offset(246, 226),
          ];
    final chipPositions = landscape
        ? const [Offset(34, 194), Offset(520, 268), Offset(36, 470)]
        : const [Offset(62, 164), Offset(664, 204), Offset(54, 370)];
    final chipTiles = [
      (AppTokens.mint.primary, AppTokens.brandDeep),
      (OnboardingPalette.tileMovie, OnboardingPalette.iconMovie),
      (OnboardingPalette.tileComic, OnboardingPalette.iconComic),
    ];

    return Stack(
      children: [
        Positioned(
          left: winLeft + 3,
          top: winTop + 9,
          width: winW,
          height: winH,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0x141F9E6E),
              borderRadius: BorderRadius.circular(26),
            ),
          ),
        ),
        Positioned(
          left: winLeft,
          top: winTop,
          width: winW,
          height: winH,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: AppTokens.mint.primarySoft.withValues(alpha: 0.25),
                  blurRadius: 30,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: Stack(
              children: [
                Positioned(
                  left: barLeft,
                  top: barTop,
                  width: barW,
                  height: barH,
                  child: Container(
                    decoration: BoxDecoration(
                      color: OnboardingPalette.bg,
                      borderRadius: BorderRadius.circular(barH / 2),
                    ),
                    child: Stack(
                      children: [
                        const Positioned(
                          left: 14,
                          top: 0,
                          bottom: 0,
                          child: Center(
                            child: Icon(
                              Icons.search,
                              size: 18,
                              color: AppTokens.brandDeep,
                            ),
                          ),
                        ),
                        Positioned(
                          left: landscape ? 40 : 44,
                          top: landscape ? 11 : 13,
                          child: Text(
                            FlutterI18n.translate(
                              context,
                              'onboarding.demoQuery',
                            ),
                            style: TextStyle(
                              fontSize: landscape ? 13.5 : 14,
                              fontWeight: FontWeight.w500,
                              height: 16 / 13.5,
                              color: AppTokens.textPrimary,
                            ),
                          ),
                        ),
                        Positioned(
                          left: landscape ? 84 : 92,
                          top: 9,
                          width: 2,
                          height: 20,
                          child: const ColoredBox(color: AppTokens.brandDeep),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: barLeft,
                  top: landscape ? 62 : 76,
                  height: tabH,
                  child: Row(
                    children: [
                      for (var i = 0; i < 4; i++) ...[
                        if (i > 0) SizedBox(width: tabGap),
                        Container(
                          width: tabW[i],
                          height: tabH,
                          decoration: BoxDecoration(
                            color: i == 0
                                ? const Color(0xFFD5F5E7)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(tabH / 2),
                            border: i == 0
                                ? null
                                : Border.all(
                                    color: OnboardingPalette.tabBorder,
                                  ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            FlutterI18n.translate(context, tabKeys[i]),
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: landscape ? 11 : 11.5,
                              fontWeight: i == 0
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: i == 0
                                  ? AppTokens.brandDeep
                                  : const Color(0xFF6E6373),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                for (var i = 0; i < 4; i++)
                  Positioned(
                    left: cardOffsets[i].dx,
                    top: cardOffsets[i].dy,
                    width: cardW,
                    height: cardH,
                    child: Container(
                      decoration: BoxDecoration(
                        color: OnboardingPalette.bg,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            left: landscape ? 8 : 10,
                            top: 14,
                            width: landscape ? 44 : 52,
                            height: landscape ? 60 : 68,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: results[i].$2,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                          Positioned(
                            left: landscape ? 62 : 72,
                            right: 8,
                            top: landscape ? 15 : 18,
                            height: 16,
                            child: Text(
                              FlutterI18n.translate(context, results[i].$1),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: landscape ? 12.5 : 13,
                                fontWeight: FontWeight.w600,
                                height: 15 / 12.5,
                                color: AppTokens.textPrimary,
                              ),
                            ),
                          ),
                          Positioned(
                            left: landscape ? 62 : 72,
                            top: landscape ? 46 : 52,
                            width: landscape ? 56 : 62,
                            height: landscape ? 20 : 22,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0xFFD5F5E7),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Center(
                                child: Text(
                                  sourceLabels[i],
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: landscape ? 9.5 : 10,
                                    fontWeight: FontWeight.w500,
                                    color: AppTokens.brandDeep,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        for (var i = 0; i < 3; i++)
          Positioned(
            left: chipPositions[i].dx,
            top: chipPositions[i].dy,
            width: 108,
            height: 42,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(21),
                border: Border.all(color: OnboardingPalette.cardBorder),
                boxShadow: [
                  BoxShadow(
                    color: OnboardingPalette.chipShadow.withValues(alpha: 0.07),
                    offset: const Offset(0, 5),
                    blurRadius: 6,
                  ),
                ],
              ),
              child: Row(
                children: [
                  const SizedBox(width: 7),
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: chipTiles[i].$1,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.play_arrow_rounded,
                      size: 16,
                      color: chipTiles[i].$2,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      sourceLabels[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 15 / 12.5,
                        color: AppTokens.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ExtArt extends StatelessWidget {
  const _ExtArt({required this.landscape});

  final bool landscape;

  @override
  Widget build(BuildContext context) {
    final winLeft = landscape ? 140.0 : 177.0;
    final winTop = landscape ? 224.0 : 106.0;
    final winW = landscape ? 380.0 : 480.0;
    final winH = landscape ? 352.0 : 380.0;
    final rowLeft = landscape ? 16.0 : 20.0;
    final rowW = landscape ? 348.0 : 440.0;
    final rowH = landscape ? 66.0 : 68.0;
    final rowTop0 = landscape ? 48.0 : 64.0;
    final rowPitch = landscape ? 74.0 : 76.0;
    final installed = FlutterI18n.translate(
      context,
      'onboarding.demoInstalled',
    );
    final installLabel = FlutterI18n.translate(
      context,
      'onboarding.demoInstall',
    );
    final rows = [
      ('onboarding.demoSourceSakura', 'onboarding.demoMetaSakura', true),
      ('onboarding.demoSourceStar', 'onboarding.demoMetaStar', true),
      ('onboarding.demoSourceCinema', 'onboarding.demoMetaCinema', true),
      ('onboarding.demoRowAge', 'onboarding.demoMetaAge', false),
    ];
    final chipPos = landscape
        ? const [Offset(26, 222), Offset(518, 440)]
        : const [Offset(34, 152), Offset(668, 398)];
    final chipLabels = ['onboarding.chipOneTap', 'onboarding.featToggle'];

    return Stack(
      children: [
        Positioned(
          left: winLeft + 3,
          top: winTop + 9,
          width: winW,
          height: winH,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0x141F9E6E),
              borderRadius: BorderRadius.circular(26),
            ),
          ),
        ),
        Positioned(
          left: winLeft,
          top: winTop,
          width: winW,
          height: winH,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: AppTokens.mint.primarySoft.withValues(alpha: 0.25),
                  blurRadius: 30,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: Stack(
              children: [
                Positioned(
                  left: landscape ? 20 : 24,
                  top: landscape ? 18 : 22,
                  height: 19,
                  child: Text(
                    FlutterI18n.translate(context, 'onboarding.demoRepoTitle'),
                    style: TextStyle(
                      fontSize: landscape ? 15 : 16,
                      fontWeight: FontWeight.w600,
                      height: 19 / 15,
                      color: AppTokens.textPrimary,
                    ),
                  ),
                ),
                Positioned(
                  right: landscape ? 16 : 20,
                  top: landscape ? 22 : 26,
                  height: 14,
                  child: Text(
                    FlutterI18n.translate(context, 'onboarding.demoRepoCount'),
                    style: TextStyle(
                      fontSize: landscape ? 11 : 11.5,
                      height: 14 / 11,
                      color: const Color(0xFF9C93A1),
                    ),
                  ),
                ),
                for (var i = 0; i < 4; i++)
                  Positioned(
                    left: rowLeft,
                    top: rowTop0 + rowPitch * i,
                    width: rowW,
                    height: rowH,
                    child: Container(
                      decoration: BoxDecoration(
                        color: OnboardingPalette.bg,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            left: 12,
                            top: landscape ? 16 : 14,
                            width: landscape ? 34 : 40,
                            height: landscape ? 34 : 40,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0xFFD5F5E7),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Center(
                                child: CustomPaint(
                                  size: Size.square(landscape ? 20 : 22),
                                  painter: const ExtensionGridPainter(),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: landscape ? 58 : 64,
                            right: landscape ? 90 : 100,
                            top: landscape ? 11 : 13,
                            height: 16,
                            child: Text(
                              FlutterI18n.translate(context, rows[i].$1),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: landscape ? 13 : 13.5,
                                fontWeight: FontWeight.w600,
                                height: 16 / 13,
                                color: AppTokens.textPrimary,
                              ),
                            ),
                          ),
                          Positioned(
                            left: landscape ? 58 : 64,
                            right: landscape ? 90 : 100,
                            top: landscape ? 32 : 35,
                            height: 13,
                            child: Text(
                              FlutterI18n.translate(context, rows[i].$2),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: landscape ? 10.5 : 11,
                                height: 13 / 10.5,
                                color: const Color(0xFF9C93A1),
                              ),
                            ),
                          ),
                          Positioned(
                            left: landscape ? 266 : 352,
                            top: 19,
                            width: landscape ? 70 : 76,
                            height: landscape ? 28 : 30,
                            child: Container(
                              decoration: BoxDecoration(
                                color: rows[i].$3
                                    ? const Color(0xFFD5F5E7)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(15),
                                border: rows[i].$3
                                    ? null
                                    : Border.all(
                                        color: const Color(0xFFD5F5E7),
                                      ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                rows[i].$3 ? installed : installLabel,
                                style: TextStyle(
                                  fontSize: landscape ? 11 : 11.5,
                                  fontWeight: FontWeight.w600,
                                  height: 13 / 11,
                                  color: AppTokens.brandDeep,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        for (var i = 0; i < 2; i++)
          Positioned(
            left: chipPos[i].dx,
            top: chipPos[i].dy,
            width: 118,
            height: 42,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(21),
                border: Border.all(color: OnboardingPalette.cardBorder),
                boxShadow: [
                  BoxShadow(
                    color: OnboardingPalette.chipShadow.withValues(alpha: 0.07),
                    offset: const Offset(0, 5),
                    blurRadius: 6,
                  ),
                ],
              ),
              child: Row(
                children: [
                  const SizedBox(width: 7),
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: i == 0
                          ? AppTokens.mint.primary
                          : OnboardingPalette.tileMovie,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      i == 0
                          ? Icons.download_outlined
                          : Icons.toggle_on_outlined,
                      size: 16,
                      color: AppTokens.brandDeep,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      FlutterI18n.translate(context, chipLabels[i]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 15 / 12.5,
                        color: AppTokens.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
