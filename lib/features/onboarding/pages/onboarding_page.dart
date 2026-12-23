import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/core/theme/tokens.dart';

const double _designWidth = 390;
const double _designHeight = 844;
const int _pageCount = 3;

/// 首次引导（Figma 320:14368 / 320:14410 / 320:14471 三屏，390×844 薄荷绿稿）：
/// 欢迎 / 聚合搜索 / 扩展生态。横向滑动或「下一步」翻页；
/// 「立即开始」与任意屏「跳过」写入首启标记并进入首页。
///
/// 布局切换口子留在 build 顶部的 SafeArea+FittedBox：后续补 iPad 横竖屏稿
/// （314:3617~3622）时，在此按屏幕尺寸替换为独立平板布局即可，三屏状态与
/// 文案/插画组件均可复用。
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _pager = PageController();
  var _index = 0;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    final router = GoRouter.of(context);
    await AppSettings.setOnboardingDone();
    if (mounted) router.go(AppRoutes.home);
  }

  void _next() {
    if (_index >= _pageCount - 1) {
      _finish();
      return;
    }
    _pager.nextPage(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOut,
    );
  }

  double get _pageOffset {
    if (_pager.hasClients && _pager.position.hasContentDimensions) {
      return (_pager.page ?? _index.toDouble()).clamp(
        0.0,
        (_pageCount - 1).toDouble(),
      );
    }
    return _index.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _Onb.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const CustomPaint(
            painter: _OnboardingBackdropPainter(),
            child: SizedBox.expand(),
          ),
          SafeArea(
            child: Center(
              child: FittedBox(
                fit: BoxFit.contain,
                child: MediaQuery.withNoTextScaling(
                  child: SizedBox(
                    width: _designWidth,
                    height: _designHeight,
                    child: Stack(
                      children: [
                        PageView(
                          controller: _pager,
                          onPageChanged: (i) => setState(() => _index = i),
                          children: [
                            _WelcomePage(onSkip: _finish, onNext: _next),
                            _SearchPage(onSkip: _finish, onNext: _next),
                            _ExtensionsPage(onSkip: _finish, onStart: _finish),
                          ],
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: AnimatedBuilder(
                              animation: _pager,
                              builder: (context, _) =>
                                  _CarouselIndicator(page: _pageOffset),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 欢迎屏双光斑背景：按设计稿 390×844 归一化铺满窗口，避免不同屏幕比例下裁边。
class _OnboardingBackdropPainter extends CustomPainter {
  const _OnboardingBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / _designWidth;
    final sy = size.height / _designHeight;
    canvas.drawRect(Offset.zero & size, Paint()..color = _Onb.bg);
    canvas.drawOval(
      Rect.fromLTWH(160 * sx, -110 * sy, 320 * sx, 270 * sy),
      Paint()..color = _Onb.blobTop.withValues(alpha: 0.9),
    );
    canvas.drawOval(
      Rect.fromLTWH(-130 * sx, 650 * sy, 300 * sx, 260 * sy),
      Paint()..color = _Onb.blobBottom.withValues(alpha: 0.72),
    );
  }

  @override
  bool shouldRepaint(_OnboardingBackdropPainter oldDelegate) => false;
}

// ---------------------------------------------------------------------------
// 屏一：欢迎
// ---------------------------------------------------------------------------

class _WelcomePage extends StatelessWidget {
  const _WelcomePage({required this.onSkip, required this.onNext});

  final VoidCallback onSkip;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final chips = <({String label, Color tile, Color icon, _ChipIcon kind})>[
      (
        label: FlutterI18n.translate(context, 'onboarding.chipAnime'),
        tile: AppTokens.mint.primary,
        icon: AppTokens.textPrimary,
        kind: _ChipIcon.play,
      ),
      (
        label: FlutterI18n.translate(context, 'onboarding.chipComic'),
        tile: _Onb.tileComic,
        icon: _Onb.iconComic,
        kind: _ChipIcon.comic,
      ),
      (
        label: FlutterI18n.translate(context, 'onboarding.chipNovel'),
        tile: _Onb.tileNovel,
        icon: _Onb.iconNovel,
        kind: _ChipIcon.novel,
      ),
      (
        label: FlutterI18n.translate(context, 'onboarding.chipMovie'),
        tile: _Onb.tileMovie,
        icon: _Onb.iconMovie,
        kind: _ChipIcon.movie,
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
        _FeatureIcon.search,
        FlutterI18n.translate(context, 'onboarding.featAggregate'),
      ),
      (
        _FeatureIcon.extension,
        FlutterI18n.translate(context, 'onboarding.featExtension'),
      ),
      (
        _FeatureIcon.download,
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
              color: _Onb.haloOuter,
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
              color: _Onb.haloInner,
            ),
          ),
        ),
        const Positioned(
          left: 38,
          top: 82,
          width: 314,
          height: 314,
          child: IgnorePointer(
            child: CustomPaint(painter: _DashedHaloPainter()),
          ),
        ),
        const Positioned(
          left: 326,
          top: 106,
          width: 18,
          height: 18,
          child: IgnorePointer(child: CustomPaint(painter: _SparkPainter())),
        ),
        const Positioned(
          left: 62,
          top: 334,
          width: 14,
          height: 14,
          child: IgnorePointer(
            child: CustomPaint(painter: _PlusSparkPainter()),
          ),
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
              border: Border.all(color: _Onb.cardBorder),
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
            child: _FloatingChip(
              label: chips[i].label,
              tileColor: chips[i].tile,
              iconColor: chips[i].icon,
              icon: chips[i].kind,
            ),
          ),
        _SkipButton(
          top: 29,
          width: 56,
          fontSize: 12.5,
          height: 15,
          onTap: onSkip,
        ),
        Positioned(
          left: 0,
          top: 452,
          width: _designWidth,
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
            child: _FeatureCard(icon: features[i].$1, label: features[i].$2),
          ),
        Positioned(
          left: 65,
          top: 704,
          width: 260,
          height: 48,
          child: _PrimaryButton(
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

class _SearchPage extends StatelessWidget {
  const _SearchPage({required this.onSkip, required this.onNext});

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
        _Onb.cover1,
      ),
      (
        FlutterI18n.translate(context, 'onboarding.demoTitleBlueLock'),
        FlutterI18n.translate(context, 'onboarding.demoSourceComic'),
        _Onb.cover2,
      ),
      (
        FlutterI18n.translate(context, 'onboarding.demoTitleOnePiece'),
        FlutterI18n.translate(context, 'onboarding.demoSourceBookshelf'),
        _Onb.cover3,
      ),
      (
        FlutterI18n.translate(context, 'onboarding.demoTitleDungeon'),
        FlutterI18n.translate(context, 'onboarding.demoSourceSakura'),
        _Onb.cover4,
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
        const _ArtPanel(),
        // 搜索条。
        Positioned(
          left: 40,
          top: 98,
          width: 310,
          height: 36,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _Onb.bg,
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
            child: CustomPaint(painter: _SearchInputIconPainter()),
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
            child: _DemoTab(label: tabs[i], selected: i == 0),
          ),
        for (var i = 0; i < results.length; i++)
          Positioned(
            left: cardPositions[i].dx,
            top: cardPositions[i].dy,
            child: _SearchResultCard(
              title: results[i].$1,
              source: results[i].$2,
              coverColor: results[i].$3,
            ),
          ),
        _SkipButton(
          top: 31,
          width: 60,
          fontSize: 14,
          height: 17,
          onTap: onSkip,
        ),
        _CopyBlock(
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
          child: _PrimaryButton(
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

class _ExtensionsPage extends StatelessWidget {
  const _ExtensionsPage({required this.onSkip, required this.onStart});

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
        const _ArtPanel(),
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
            child: _RepoRow(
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
        _SkipButton(
          top: 31,
          width: 60,
          fontSize: 14,
          height: 17,
          onTap: onSkip,
        ),
        _CopyBlock(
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
          child: _PrimaryButton(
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

class _SkipButton extends StatelessWidget {
  const _SkipButton({
    required this.top,
    required this.width,
    required this.fontSize,
    required this.height,
    required this.onTap,
  });

  final double top;
  final double width;
  final double fontSize;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: _designWidth - 314 - width,
      top: top - 8,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: SizedBox(
            width: width,
            child: Text(
              FlutterI18n.translate(context, 'onboarding.skip'),
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w400,
                height: height / fontSize,
                color: AppTokens.textTertiary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingChip extends StatelessWidget {
  const _FloatingChip({
    required this.label,
    required this.tileColor,
    required this.iconColor,
    required this.icon,
  });

  final String label;
  final Color tileColor;
  final Color iconColor;
  final _ChipIcon icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 94,
      height: 38,
      decoration: BoxDecoration(
        color: AppTokens.surface,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: _Onb.cardBorder),
        boxShadow: [
          BoxShadow(
            color: _Onb.chipShadow.withValues(alpha: 0.07),
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            left: 8,
            top: 7,
            width: 24,
            height: 24,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: tileColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Center(
                child: IgnorePointer(
                  child: CustomPaint(
                    size: const Size.square(12),
                    painter: _ChipIconPainter(icon, iconColor),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 38,
            top: 10,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 15 / 12,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({required this.icon, required this.label});

  final _FeatureIcon icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 110,
      height: 78,
      decoration: BoxDecoration(
        color: AppTokens.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 12,
            top: 14,
            width: 28,
            height: 28,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: _Onb.featureIconBg,
              ),
              child: Center(
                child: IgnorePointer(
                  child: CustomPaint(
                    size: const Size.square(16),
                    painter: _FeatureIconPainter(icon),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            top: 52,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                height: 14 / 11.5,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 第二/三屏共用插画底：浅绿面板 + 白色窗口。
class _ArtPanel extends StatelessWidget {
  const _ArtPanel();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: const [
        Positioned(
          left: 16,
          top: 68,
          width: 358,
          height: 340,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _Onb.artPanel,
              borderRadius: BorderRadius.all(Radius.circular(24)),
            ),
          ),
        ),
        Positioned(
          left: 28,
          top: 84,
          width: 334,
          height: 308,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppTokens.surface,
              borderRadius: BorderRadius.all(Radius.circular(16)),
            ),
          ),
        ),
      ],
    );
  }
}

class _DemoTab extends StatelessWidget {
  const _DemoTab({required this.label, required this.selected});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? AppTokens.mint.primaryContainer : AppTokens.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: selected ? AppTokens.mint.primary : _Onb.tabBorder,
        ),
      ),
      child: Center(
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            height: 13 / 10.5,
            color: selected ? AppTokens.brandDeep : AppTokens.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _SearchResultCard extends StatelessWidget {
  const _SearchResultCard({
    required this.title,
    required this.source,
    required this.coverColor,
  });

  final String title;
  final String source;
  final Color coverColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 148,
      height: 88,
      decoration: BoxDecoration(
        color: _Onb.bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 8,
            top: 8,
            width: 50,
            height: 68,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: coverColor,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          Positioned(
            left: 66,
            top: 16,
            width: 76,
            child: Text(
              title,
              maxLines: 2,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                height: 14 / 11.5,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Positioned(
            left: 66,
            top: 42,
            width: 64,
            height: 20,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppTokens.mint.primaryContainer,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Center(
                child: Text(
                  source,
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w500,
                    height: 11 / 9.5,
                    color: AppTokens.brandDeep,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RepoRow extends StatelessWidget {
  const _RepoRow({
    required this.name,
    required this.meta,
    required this.installed,
    required this.installedLabel,
    required this.installLabel,
  });

  final String name;
  final String meta;
  final bool installed;
  final String installedLabel;
  final String installLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 314,
      height: 56,
      decoration: BoxDecoration(
        color: _Onb.bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 10,
            top: 10,
            width: 36,
            height: 36,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppTokens.mint.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Center(
                child: IgnorePointer(
                  child: CustomPaint(
                    size: Size.square(22),
                    painter: _ExtensionGridPainter(),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 56,
            top: 8,
            child: Text(
              name,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 15 / 12.5,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Positioned(
            left: 56,
            top: 30,
            child: Text(
              meta,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w400,
                height: 12 / 10,
                color: AppTokens.textTertiary,
              ),
            ),
          ),
          Positioned(
            left: 244,
            top: 14,
            width: 60,
            height: 28,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: installed
                    ? AppTokens.mint.primaryContainer
                    : AppTokens.surface,
                borderRadius: BorderRadius.circular(16),
                border: installed
                    ? null
                    : Border.all(color: AppTokens.brandDeep),
              ),
              child: Center(
                child: Text(
                  installed ? installedLabel : installLabel,
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    height: 13 / 10.5,
                    color: AppTokens.brandDeep,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 第二/三屏标题、描述与两个勾选要点。
class _CopyBlock extends StatelessWidget {
  const _CopyBlock({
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
          child: _Bullet(label: bullet1),
        ),
        Positioned(
          left: 200,
          top: 576,
          height: 18,
          child: _Bullet(label: bullet2),
        ),
      ],
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const IgnorePointer(
          child: CustomPaint(
            size: Size.square(18),
            painter: _CheckIconPainter(),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            height: 15 / 12,
            color: AppTokens.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.fontSize,
    required this.lineHeight,
    required this.radius,
    required this.onTap,
  });

  final String label;
  final double fontSize;
  final double lineHeight;
  final double radius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTokens.mint.primary,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: Center(
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              height: lineHeight / fontSize,
              color: AppTokens.surface,
            ),
          ),
        ),
      ),
    );
  }
}

/// 底部轮播指示器：三屏共用一套「选中长条 24 + 未选圆点 6」样式，段间距恒为 6px。
/// 跟随 PageController 连续页码计算各段激活权重，宽度、横向位置与颜色随滑动连续过渡。
class _CarouselIndicator extends StatelessWidget {
  const _CarouselIndicator({required this.page});

  final double page;

  static const _gap = 6.0;
  static const _groupLeft = (_designWidth - 48) / 2;
  static const _activeColor = AppTokens.brandDeep;
  static const _idleColor = _Onb.indicatorIdle;

  @override
  Widget build(BuildContext context) {
    final t = page.clamp(0.0, _pageCount - 1.0);
    final widths = [
      for (var i = 0; i < _pageCount; i++) 6 + 18 * _weight(i, t),
    ];
    // 三屏权重之和恒为 1，总宽恒为 48，整组始终居中且段间距均为 _gap。
    return Stack(
      children: [
        for (var i = 0; i < _pageCount; i++)
          _segment(
            i,
            widths[i],
            left:
                _groupLeft +
                widths.take(i).fold(0.0, (sum, w) => sum + w + _gap),
            weight: _weight(i, t),
          ),
      ],
    );
  }

  static double _weight(int i, double t) => (1 - (t - i).abs()).clamp(0.0, 1.0);

  Widget _segment(
    int i,
    double width, {
    required double left,
    required double weight,
  }) {
    return Positioned(
      left: left,
      top: 806,
      width: width,
      height: 5,
      child: Container(
        key: ValueKey('onboarding-indicator-$i'),
        decoration: BoxDecoration(
          color: Color.lerp(_idleColor, _activeColor, weight),
          borderRadius: BorderRadius.circular(2.5),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 矢量图标绘制（坐标取自 Figma 导出路径）
// ---------------------------------------------------------------------------

enum _ChipIcon { play, comic, novel, movie }

class _ChipIconPainter extends CustomPainter {
  const _ChipIconPainter(this.icon, this.color);

  final _ChipIcon icon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 12);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1143
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (icon) {
      case _ChipIcon.play:
        final path = Path()
          ..moveTo(4.2857, 3.6001)
          ..lineTo(4.2857, 10.1144)
          ..lineTo(9.4286, 6.8572)
          ..close();
        canvas.drawPath(path, paint);
      case _ChipIcon.comic:
        final path = Path()
          ..moveTo(2.5714, 3.4287)
          ..lineTo(11.1429, 3.4287)
          ..lineTo(11.1429, 11.1429)
          ..lineTo(2.5714, 11.1429)
          ..close();
        canvas.drawPath(path, paint);
        canvas.drawLine(
          const Offset(4.7143, 5.5716),
          const Offset(9, 5.5716),
          paint,
        );
        canvas.drawLine(
          const Offset(4.7143, 7.7143),
          const Offset(7.2857, 7.7143),
          paint,
        );
      case _ChipIcon.novel:
        final path = Path()
          ..moveTo(3.4286, 3)
          ..lineTo(9, 3)
          ..cubicTo(9.341, 3, 9.668, 3.1355, 9.9091, 3.3766)
          ..cubicTo(10.1502, 3.6177, 10.2857, 3.9447, 10.2857, 4.2857)
          ..lineTo(10.2857, 10.7143)
          ..lineTo(4.7143, 10.7143)
          ..cubicTo(4.3733, 10.7143, 4.0463, 10.5788, 3.8051, 10.3377)
          ..cubicTo(3.564, 10.0966, 3.4286, 9.7696, 3.4286, 9.4286)
          ..close();
        canvas.drawPath(path, paint);
      case _ChipIcon.movie:
        final path = Path()
          ..moveTo(2.5714, 4.2856)
          ..lineTo(11.1429, 4.2856)
          ..lineTo(11.1429, 10.2857)
          ..lineTo(2.5714, 10.2857)
          ..close();
        canvas.drawPath(path, paint);
        canvas.drawLine(
          const Offset(2.5714, 6.4286),
          const Offset(11.1429, 6.4286),
          paint,
        );
        canvas.drawLine(
          const Offset(4.7143, 4.2856),
          const Offset(4.7143, 6.4286),
          paint,
        );
        canvas.drawLine(
          const Offset(7.2857, 4.2856),
          const Offset(7.2857, 6.4286),
          paint,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ChipIconPainter oldDelegate) =>
      oldDelegate.icon != icon || oldDelegate.color != color;
}

enum _FeatureIcon { search, extension, download }

class _FeatureIconPainter extends CustomPainter {
  const _FeatureIconPainter(this.icon);

  final _FeatureIcon icon;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 16);
    final stroke = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (icon) {
      case _FeatureIcon.search:
        canvas.drawCircle(const Offset(7, 7), 4.4, stroke);
        canvas.drawLine(const Offset(10.4, 10.4), const Offset(14, 14), stroke);
      case _FeatureIcon.extension:
        final square = Paint()
          ..color = AppTokens.brandDeep
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4;
        for (final rect in const [
          Rect.fromLTRB(2, 2, 7, 7),
          Rect.fromLTRB(9, 2, 14, 7),
          Rect.fromLTRB(2, 9, 7, 14),
        ]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(1.4)),
            square,
          );
        }
        canvas.drawLine(
          const Offset(11.5, 9.5),
          const Offset(11.5, 13.5),
          stroke,
        );
        canvas.drawLine(
          const Offset(9.5, 11.5),
          const Offset(13.5, 11.5),
          stroke,
        );
      case _FeatureIcon.download:
        canvas.drawLine(const Offset(8, 2.5), const Offset(8, 10), stroke);
        final arrow = Path()
          ..moveTo(5.2, 7.4)
          ..lineTo(8, 10.2)
          ..lineTo(10.8, 7.4);
        canvas.drawPath(arrow, stroke);
        canvas.drawLine(
          const Offset(2.5, 12.8),
          const Offset(13.5, 12.8),
          stroke,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FeatureIconPainter oldDelegate) =>
      oldDelegate.icon != icon;
}

class _ExtensionGridPainter extends CustomPainter {
  const _ExtensionGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 22);
    final square = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65;
    for (final rect in const [
      Rect.fromLTRB(2.75, 2.75, 9.625, 9.625),
      Rect.fromLTRB(2.75, 12.375, 9.625, 19.25),
      Rect.fromLTRB(12.375, 12.375, 19.25, 19.25),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(1.65)),
        square,
      );
    }
    final plus = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      const Offset(15.8125, 2.75),
      const Offset(15.8125, 9.625),
      plus,
    );
    canvas.drawLine(
      const Offset(12.375, 6.1875),
      const Offset(19.25, 6.1875),
      plus,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ExtensionGridPainter oldDelegate) => false;
}

class _CheckIconPainter extends CustomPainter {
  const _CheckIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 18;
    canvas.save();
    canvas.scale(scale);
    canvas.drawCircle(
      const Offset(9, 9),
      7.5,
      Paint()..color = AppTokens.brandDeep,
    );
    final check = Path()
      ..moveTo(6, 9.15)
      ..lineTo(7.95, 11.1)
      ..lineTo(12, 7.125);
    canvas.drawPath(
      check,
      Paint()
        ..color = AppTokens.surface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CheckIconPainter oldDelegate) => false;
}

class _DashedHaloPainter extends CustomPainter {
  const _DashedHaloPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 314;
    final center = Offset(157 * scale, 157 * scale);
    final rect = Rect.fromCircle(center: center, radius: 149 * scale);
    const count = 72;
    const periodAngle = 2 * math.pi / count;
    final sweep = periodAngle * (5 / 13);
    final paint = Paint()
      ..color = _Onb.haloRing.withValues(alpha: 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4 * scale;
    for (var i = 0; i < count; i++) {
      canvas.drawArc(rect, i * periodAngle - sweep / 2, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedHaloPainter oldDelegate) => false;
}

class _SparkPainter extends CustomPainter {
  const _SparkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(11.07, 6.93)
      ..lineTo(18, 9)
      ..lineTo(11.07, 11.07)
      ..lineTo(9, 18)
      ..lineTo(6.93, 11.07)
      ..lineTo(0, 9)
      ..lineTo(6.93, 6.93)
      ..close();
    canvas.save();
    canvas.scale(size.width / 18);
    final scaled = path.transform(
      Matrix4.diagonal3Values(size.width / 18, size.height / 18, 1).storage,
    );
    canvas.restore();
    canvas.drawPath(scaled, Paint()..color = AppTokens.mint.primary);
  }

  @override
  bool shouldRepaint(_SparkPainter oldDelegate) => false;
}

class _PlusSparkPainter extends CustomPainter {
  const _PlusSparkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 14);
    final paint = Paint()
      ..color = AppTokens.brandDeep.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(7, 1), const Offset(7, 13), paint);
    canvas.drawLine(const Offset(1, 7), const Offset(13, 7), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PlusSparkPainter oldDelegate) => false;
}

class _SearchInputIconPainter extends CustomPainter {
  const _SearchInputIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 18);
    final paint = Paint()
      ..color = AppTokens.textTertiary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(const Offset(8.25, 8.25), 4.875, paint);
    canvas.drawLine(const Offset(12, 12), const Offset(15, 15), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SearchInputIconPainter oldDelegate) => false;
}

/// 引导页专属色（Figma 320:14368~320:14471 导出值；品牌/中性色复用 [AppTokens]）。
abstract final class _Onb {
  static const Color bg = Color(0xFFF4FAF7);
  static const Color blobTop = Color(0xFFDFF6EA);
  static const Color blobBottom = Color(0xFFE3F8EE);
  static const Color haloOuter = Color(0xFFE9F9F1);
  static const Color haloInner = Color(0xFFDEF4E9);
  static const Color haloRing = Color(0xFF8FDDBB);
  static const Color cardBorder = Color(0xFFE4EAE7);
  static const Color artPanel = Color(0xFFE4F5ED);
  static const Color tabBorder = Color(0xFFE5ECE8);
  static const Color chipShadow = Color(0xFF1F3D30);
  static const Color featureIconBg = Color(0xFFE5F8EF);
  static const Color indicatorIdle = Color(0xFFD4E2DB);
  static const Color tileComic = Color(0xFFFFE0C2);
  static const Color tileNovel = Color(0xFFDED4FF);
  static const Color tileMovie = Color(0xFFCFE6FF);
  static const Color iconComic = Color(0xFF8A4E1C);
  static const Color iconNovel = Color(0xFF5A3E9E);
  static const Color iconMovie = Color(0xFF245B8F);
  static const Color cover1 = Color(0xFFF4B29B);
  static const Color cover2 = Color(0xFF93D8BD);
  static const Color cover3 = Color(0xFF95B6E0);
  static const Color cover4 = Color(0xFFD5B0CF);
}
