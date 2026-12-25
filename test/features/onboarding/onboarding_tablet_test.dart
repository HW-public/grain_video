import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/features/onboarding/pages/onboarding_page.dart';
import 'package:grain_video/features/onboarding/widgets/onboarding_tablet_view.dart';

void main() {
  Future<void> pumpTabletOnboarding(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    AppSettings.onboardingDone = false;
    final i18nDelegate = FlutterI18nDelegate(
      translationLoader: FileTranslationLoader(
        basePath: 'assets/l10n',
        fallbackFile: 'zh',
        useCountryCode: false,
      ),
    );
    final router = GoRouter(
      initialLocation: '/onboarding',
      routes: [
        GoRoute(
          path: '/onboarding',
          builder: (_, __) => const OnboardingPage(),
        ),
        GoRoute(
          path: '/',
          builder: (_, __) => const Scaffold(body: Text('首页占位')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          theme: ThemeData(useMaterial3: true),
          routerConfig: router,
          localizationsDelegates: [
            i18nDelegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('zh')],
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('iPad 竖屏 834×1194：三屏独立布局翻页与「立即开始」进入首页', (tester) async {
    await pumpTabletOnboarding(tester, const Size(834, 1194));
    expect(find.byType(OnboardingTabletView), findsOneWidget);
    expect(find.text('01 · 欢迎'), findsOneWidget);
    expect(find.text('开始使用'), findsOneWidget);
    expect(find.text('先看看'), findsOneWidget);
    expect(find.text('跳过'), findsOneWidget);

    // 原生画布尺寸下标题中心应对齐设计稿 y=590+23。
    final titleCenter = tester.getCenter(
      find.byKey(const ValueKey('ob-tablet-title')),
    );
    expect(titleCenter.dy, closeTo(613, 0.5));

    await tester.tap(find.byKey(const ValueKey('ob-tablet-cta')));
    await tester.pumpAndSettle();
    expect(find.text('02 · 聚合搜索'), findsOneWidget);
    expect(find.text('下一步'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ob-tablet-cta')));
    await tester.pumpAndSettle();
    expect(find.text('03 · 扩展生态'), findsOneWidget);
    expect(find.text('立即开始'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ob-tablet-cta')));
    await tester.pumpAndSettle();
    expect(find.text('首页占位'), findsOneWidget);
    expect(AppSettings.onboardingDone, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('iPad 横屏 1194×834：左右分栏、进度计数与「跳过」进入首页', (tester) async {
    await pumpTabletOnboarding(tester, const Size(1194, 834));
    expect(find.byType(OnboardingTabletView), findsOneWidget);
    expect(find.text('01 · 欢迎'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);

    // 原生画布下主按钮位于 x668 y636 380×56。
    final ctaRect = tester.getRect(find.byKey(const ValueKey('ob-tablet-cta')));
    expect(ctaRect.left, closeTo(668, 0.5));
    expect(ctaRect.top, closeTo(636, 0.5));
    expect(ctaRect.width, closeTo(380, 0.5));

    // 进度条与页码对齐 Figma 314:3617：prog-0 (668,752)，文字 (756,746)。
    final progRect = tester.getRect(
      find.byKey(const ValueKey('ob-tablet-progress')),
    );
    expect(progRect.left, closeTo(668, 0.5));
    expect(progRect.top, closeTo(746, 0.5));
    final countLeft = tester.getTopLeft(find.text('1 / 3'));
    expect(countLeft.dx, closeTo(756, 0.5));
    expect(countLeft.dy, closeTo(746, 0.5));

    await tester.tap(find.byKey(const ValueKey('ob-tablet-skip')));
    await tester.pumpAndSettle();
    expect(find.text('首页占位'), findsOneWidget);
    expect(AppSettings.onboardingDone, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('iPad 矮横屏 1066×600：画布等比缩放无溢出且按钮可点', (tester) async {
    await pumpTabletOnboarding(tester, const Size(1066, 600));
    expect(find.byType(OnboardingTabletView), findsOneWidget);
    expect(find.text('01 · 欢迎'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('ob-tablet-cta')));
    await tester.pumpAndSettle();
    expect(find.text('02 · 聚合搜索'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
