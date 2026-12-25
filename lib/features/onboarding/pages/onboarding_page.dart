import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/features/onboarding/widgets/carousel_indicator.dart';
import 'package:grain_video/features/onboarding/widgets/extensions_page.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_backdrop_painter.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_metrics.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_tablet_view.dart';
import 'package:grain_video/features/onboarding/widgets/search_page.dart';
import 'package:grain_video/features/onboarding/widgets/welcome_page.dart';

/// 首次引导：手机按 Figma 320:14368 / 320:14410 / 320:14471（390×844），
/// iPad 竖/横屏按 314:3618·314:3620·314:3622 与 314:3617·314:3619·314:3621
/// 独立布局。横向滑动或主按钮翻页；跳过与末屏「立即开始」写入首启标记并进入首页。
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
    if (_index >= onboardingPageCount - 1) {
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
        (onboardingPageCount - 1).toDouble(),
      );
    }
    return _index.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    if (!Breakpoints.isHandset(MediaQuery.sizeOf(context))) {
      return Scaffold(
        backgroundColor: OnboardingPalette.bg,
        body: OnboardingTabletView(
          pager: _pager,
          index: _index,
          onPageChanged: (i) => setState(() => _index = i),
          onSkip: _finish,
          onNext: _next,
          onFinish: _finish,
        ),
      );
    }

    return Scaffold(
      backgroundColor: OnboardingPalette.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const CustomPaint(
            painter: OnboardingBackdropPainter(),
            child: SizedBox.expand(),
          ),
          SafeArea(
            child: Center(
              child: FittedBox(
                fit: BoxFit.contain,
                child: MediaQuery.withNoTextScaling(
                  child: SizedBox(
                    width: onboardingDesignWidth,
                    height: onboardingDesignHeight,
                    child: Stack(
                      children: [
                        PageView(
                          controller: _pager,
                          onPageChanged: (i) => setState(() => _index = i),
                          children: [
                            WelcomePage(onSkip: _finish, onNext: _next),
                            OnboardingSearchPage(
                              onSkip: _finish,
                              onNext: _next,
                            ),
                            OnboardingExtensionsPage(
                              onSkip: _finish,
                              onStart: _finish,
                            ),
                          ],
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: AnimatedBuilder(
                              animation: _pager,
                              builder: (context, _) =>
                                  CarouselIndicator(page: _pageOffset),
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
