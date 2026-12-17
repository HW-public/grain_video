import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/features/onboarding/pages/onboarding_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late GoRouter router;

  Future<void> pumpOnboarding(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double bottomInset = 0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewPadding = FakeViewPadding(bottom: bottomInset, top: 28);
    addTearDown(tester.view.reset);
    final i18nDelegate = FlutterI18nDelegate(
      translationLoader: FileTranslationLoader(
        basePath: 'assets/l10n',
        fallbackFile: 'zh',
        useCountryCode: false,
      ),
    );
    router = GoRouter(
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

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppSettings.onboardingDone = false;
  });

  testWidgets('390x844 欢迎屏文案齐全且无溢出', (tester) async {
    await pumpOnboarding(tester);
    for (final text in [
      '禾禾影视',
      '番剧',
      '漫画',
      '小说',
      '电影',
      '一款聚合番剧、漫画与小说的开源观影应用\n让每一次追更都有迹可循',
      '多源聚合',
      '扩展生态',
      '离线下载',
      '下一步',
      '跳过',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(find.text('开始使用'), findsNothing);
    expect(find.text('先看看'), findsNothing);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('「下一步」→ 聚合搜索 → 下一步 → 扩展生态 → 立即开始进入首页', (tester) async {
    await pumpOnboarding(tester);
    await tester.tap(find.text('下一步').first);
    await tester.pumpAndSettle();
    for (final text in [
      '一搜即达',
      '芙莉莲',
      '全部',
      '葬送的芙莉莲',
      '蓝色监狱 第二季',
      '海贼王',
      '迷宫饭',
      '多源结果同屏聚合',
      '关键词联想与热门榜单',
      '下一步',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    for (final text in [
      '无限扩展',
      '扩展仓库',
      '已安装 3 / 12',
      'v2.4.1 · 高清影视专线',
      'v3.0.2 · 弹幕追番',
      '社区仓库一键安装',
      '按源管理，随时启用或停用',
      '立即开始',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('已安装'), findsNWidgets(3));
    expect(find.text('安装'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('立即开始'));
    await tester.pumpAndSettle();
    expect(find.text('首页占位'), findsOneWidget);
    expect(AppSettings.onboardingDone, isTrue);
  });

  testWidgets('欢迎屏「跳过」直接进入首页并写入首启标记', (tester) async {
    await pumpOnboarding(tester);
    await tester.tap(find.text('跳过'));
    await tester.pumpAndSettle();
    expect(find.text('首页占位'), findsOneWidget);
    expect(AppSettings.onboardingDone, isTrue);
  });

  testWidgets('任意屏「跳过」直接进入首页；横向滑动可翻页', (tester) async {
    await pumpOnboarding(tester);
    await tester.drag(find.byType(PageView), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(find.text('一搜即达'), findsOneWidget);
    await tester.tap(find.text('跳过'));
    await tester.pumpAndSettle();
    expect(find.text('首页占位'), findsOneWidget);
    expect(AppSettings.onboardingDone, isTrue);
  });

  testWidgets('不同手机尺寸与底部安全区下等比缩放无溢出', (tester) async {
    for (final size in [const Size(360, 800), const Size(430, 932)]) {
      await pumpOnboarding(tester, size: size, bottomInset: 24);
      await tester.pumpAndSettle();
      expect(find.text('下一步'), findsWidgets);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('底部轮播指示器随翻页连续过渡并还原各屏样式', (tester) async {
    await pumpOnboarding(tester);

    double widthOf(int i) => tester
        .widget<Positioned>(
          find
              .ancestor(
                of: find.byKey(ValueKey('onboarding-indicator-$i')),
                matching: find.byType(Positioned),
              )
              .first,
        )
        .width!;
    double leftOf(int i) => tester
        .widget<Positioned>(
          find
              .ancestor(
                of: find.byKey(ValueKey('onboarding-indicator-$i')),
                matching: find.byType(Positioned),
              )
              .first,
        )
        .left!;
    Color colorOf(int i) =>
        (tester
                    .widget<Container>(
                      find.byKey(ValueKey('onboarding-indicator-$i')),
                    )
                    .decoration!
                as BoxDecoration)
            .color!;

    void expectUniformGap() {
      for (var i = 0; i < 2; i++) {
        expect(leftOf(i + 1) - (leftOf(i) + widthOf(i)), closeTo(6, 0.001));
      }
      expect(leftOf(0), closeTo(171, 0.001));
      expect(leftOf(2) + widthOf(2), closeTo(219, 0.001));
    }

    const active = Color(0xFF1F9E6E);
    const idle = Color(0xFFD4E2DB);

    expect(widthOf(0), 24);
    expect(widthOf(1), 6);
    expect(widthOf(2), 6);
    expect(colorOf(0), active);
    expect(colorOf(1), idle);
    expectUniformGap();

    await tester.tap(find.text('下一步').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(widthOf(0), greaterThan(6));
    expect(widthOf(0), lessThan(24));
    expect(widthOf(1), greaterThan(6));
    expect(widthOf(1), lessThan(24));
    expect(widthOf(2), 6);
    expect(colorOf(1), isNot(active));
    expect(colorOf(1), isNot(idle));
    expectUniformGap();

    await tester.pumpAndSettle();
    expect(widthOf(0), 6);
    expect(widthOf(1), 24);
    expect(widthOf(2), 6);
    expect(colorOf(0), idle);
    expect(colorOf(1), active);
    expectUniformGap();

    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(widthOf(0), 6);
    expect(widthOf(1), 6);
    expect(widthOf(2), 24);
    expect(colorOf(1), idle);
    expect(colorOf(2), active);
    expectUniformGap();
  });
}
