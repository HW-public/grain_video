import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/features/onboarding/widgets/carousel_indicator.dart';
import 'package:grain_video/features/onboarding/widgets/extensions_page.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_backdrop_painter.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_metrics.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_palette.dart';
import 'package:grain_video/features/onboarding/widgets/search_page.dart';
import 'package:grain_video/features/onboarding/widgets/welcome_page.dart';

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
