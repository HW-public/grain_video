import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/app.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/features/extensions/pages/extensions_page.dart';
import 'package:grain_video/features/home/pages/home_page.dart';
import 'package:grain_video/router.dart';

void main() {
  testWidgets('entry is home page; extensions page keeps design tokens', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: HeHeApp()));
    // 首页有常驻加载态（DB/插件异步），不能用 pumpAndSettle。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 启动直达首页（调试入口已撤销）。
    expect(find.byType(HomePage), findsOneWidget);

    // 跳到扩展管理页验证设计 token。
    appRouter.go(AppRoutes.extensions);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(ExtensionsPage), findsOneWidget);
    // 底部主按钮（go_router 叠放，首页的按钮仍在树中，断言至少一个）。
    expect(find.byType(FilledButton), findsWidgets);
    final installBtnFinder = find.descendant(
      of: find.byType(ExtensionsPage),
      matching: find.byType(FilledButton),
    );
    expect(tester.getSize(installBtnFinder), const Size(280, 48));
    final installBtn = tester.widget<FilledButton>(installBtnFinder);
    expect(
      installBtn.style!.backgroundColor!.resolve({}),
      AppTheme.light().colorScheme.primary,
    );
    expect(
      installBtn.style!.foregroundColor!.resolve({}),
      AppTokens.textPrimary,
    );
    final shape =
        installBtn.style!.shape!.resolve({})! as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(AppTokens.radiusButton));
    final label = tester.widget<Text>(
      find.descendant(of: installBtnFinder, matching: find.byType(Text)),
    );
    expect(label.style?.color, AppTokens.textPrimary);
    expect(label.style?.fontSize, 14);
    expect(label.style?.fontWeight, FontWeight.w600);
    // Scaffold 是 ExtensionsPage 的子节点（页面自建 Scaffold）。
    final scaffold = tester.widget<Scaffold>(
      find.descendant(
        of: find.byType(ExtensionsPage),
        matching: find.byType(Scaffold),
      ),
    );
    // 页面不再硬编码底色，生效值来自主题（默认亮色）。
    final pageContext = tester.element(find.byType(ExtensionsPage));
    expect(
      scaffold.backgroundColor ?? Theme.of(pageContext).scaffoldBackgroundColor,
      AppTheme.light().scaffoldBackgroundColor,
    );
    // 首页无插件时也用 EmptyState（go_router 叠放仍在树中），锚定到 ExtensionsPage。
    expect(
      find.descendant(
        of: find.byType(ExtensionsPage),
        matching: find.byType(EmptyState),
      ),
      findsOneWidget,
    );
    // 离线测试环境下进页静默检查更新失败会弹 toast，等 2s 自动消失的
    // 计时器走完，避免测试结束时还有挂起的 Timer。
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });

  testWidgets('平板横屏扩展管理按 301:1639 使用 400×48 底部安装按钮', (tester) async {
    tester.view.physicalSize = const Size(1066, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    appRouter.go(AppRoutes.extensions);
    await tester.pumpWidget(const ProviderScope(child: HeHeApp()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final installBtn = find.descendant(
      of: find.byType(ExtensionsPage),
      matching: find.byType(FilledButton),
    );
    expect(installBtn, findsOneWidget);
    expect(tester.getSize(installBtn), const Size(400, 48));
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });
}
