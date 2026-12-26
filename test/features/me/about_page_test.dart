import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/core/update/app_release.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/core/update/update_check.dart';
import 'package:grain_video/features/me/pages/about_page.dart';
import 'package:grain_video/features/me/pages/logs_page.dart';
import 'package:grain_video/features/me/routes.dart';
import 'package:grain_video/router.dart';

const _packageInfoChannel = MethodChannel(
  'dev.fluttercommunity.plus/package_info',
);

Widget _buildApp({String initialLocation = MeRoutes.about}) {
  final i18nDelegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  return MaterialApp.router(
    theme: AppTheme.light(),
    routerConfig: buildAppRouter(initialLocation: initialLocation),
    localizationsDelegates: [
      i18nDelegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('zh')],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    AppLogger.clear();
    messenger.setMockMethodCallHandler(_packageInfoChannel, (call) async {
      if (call.method == 'getAll') {
        return {
          'appName': '禾禾影视',
          'packageName': 'top.wprop.grain_video',
          'version': '1.4.0',
          'buildNumber': '9',
          'buildSignature': '',
          'installerStore': 'test',
        };
      }
      return null;
    });
  });

  tearDown(() {
    AppUpdater.debugFetchOverride = null;
    manualUpdateChecking.value = false;
    availableUpdate.value = null;
    messenger.setMockMethodCallHandler(_packageInfoChannel, null);
  });

  testWidgets(
    'manual check shows inline spinner, blocks re-tap and toasts result',
    (tester) async {
      final completer = Completer<Object?>();
      var calls = 0;
      AppUpdater.debugFetchOverride = () {
        calls++;
        return completer.future.then((_) => null);
      };

      await tester.pumpWidget(_buildApp());
      await tester.pumpAndSettle();

      final row = find.byKey(const Key('about-check-update'));
      Finder rowText(String text) =>
          find.descendant(of: row, matching: find.text(text));

      expect(find.byType(AboutPage), findsOneWidget);
      expect(find.text('检查更新'), findsOneWidget);
      expect(rowText('已经是最新版本了'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.tap(row);
      await tester.pump();

      expect(calls, 1);
      expect(rowText('正在检查更新…'), findsOneWidget);
      expect(rowText('已经是最新版本了'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.tap(row);
      await tester.pump();
      expect(calls, 1);

      completer.complete(null);
      await tester.pump();
      await tester.pump();

      expect(rowText('正在检查更新…'), findsNothing);
      expect(rowText('已经是最新版本了'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('已经是最新版本了'), findsNWidgets(2));

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed manual check resets row and shows error toast', (
    tester,
  ) async {
    final completer = Completer<Object?>();
    AppUpdater.debugFetchOverride = () => completer.future.then((_) => null);

    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    final row = find.byKey(const Key('about-check-update'));
    await tester.tap(row);
    await tester.pump();
    expect(
      find.descendant(of: row, matching: find.text('正在检查更新…')),
      findsOneWidget,
    );

    completer.completeError(StateError('network down'));
    await tester.pump();
    await tester.pump();

    expect(find.text('正在检查更新…'), findsNothing);
    expect(find.text('已经是最新版本了'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('检查更新失败，请稍后重试'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving about page still shows global update dialog', (
    tester,
  ) async {
    final completer = Completer<AppRelease?>();

    await tester.pumpWidget(_buildApp(initialLocation: MeRoutes.logs));
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.byType(LogsPage))).push(MeRoutes.about);
    await tester.pumpAndSettle();

    AppUpdater.debugFetchOverride = () => completer.future;
    await tester.tap(find.byKey(const Key('about-check-update')));
    await tester.pump();
    expect(find.text('正在检查更新…'), findsOneWidget);

    GoRouter.of(tester.element(find.byType(AboutPage))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(AboutPage), findsNothing);

    completer.complete(
      const AppRelease(
        tagName: 'v9.9.9',
        notes: '全局弹窗测试',
        apkUrl: 'https://example.com/app.apk',
        force: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.text('立即更新'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving about page still shows manual check toast', (
    tester,
  ) async {
    final completer = Completer<AppRelease?>();

    await tester.pumpWidget(_buildApp(initialLocation: MeRoutes.logs));
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.byType(LogsPage))).push(MeRoutes.about);
    await tester.pumpAndSettle();

    AppUpdater.debugFetchOverride = () => completer.future;
    await tester.tap(find.byKey(const Key('about-check-update')));
    await tester.pump();

    GoRouter.of(tester.element(find.byType(AboutPage))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(AboutPage), findsNothing);
    expect(find.text('已经是最新版本了'), findsNothing);

    completer.complete(null);
    await tester.pump();
    await tester.pump();

    expect(find.byType(LogsPage), findsOneWidget);
    expect(find.text('已经是最新版本了'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('re-entering about page keeps pending check loading state', (
    tester,
  ) async {
    final completer = Completer<AppRelease?>();
    var calls = 0;
    AppUpdater.debugFetchOverride = () {
      calls++;
      return completer.future;
    };

    await tester.pumpWidget(_buildApp(initialLocation: MeRoutes.logs));
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.byType(LogsPage))).push(MeRoutes.about);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('about-check-update')));
    await tester.pump();
    expect(calls, 1);
    expect(find.text('正在检查更新…'), findsOneWidget);

    GoRouter.of(tester.element(find.byType(AboutPage))).pop();
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.byType(LogsPage))).push(MeRoutes.about);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('正在检查更新…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.tap(find.byKey(const Key('about-check-update')));
    await tester.pump();
    expect(calls, 1);

    completer.complete(null);
    await tester.pump();
    await tester.pump();
    expect(find.text('正在检查更新…'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'available update shows version in row and resets when up to date',
    (tester) async {
      // setUp 里模拟的当前版本为 1.4.0
      var latestTag = 'v9.9.9';
      AppUpdater.debugFetchOverride = () async => AppRelease(
        tagName: latestTag,
        notes: '- feat: 新版本',
        apkUrl: 'https://example.com/app.apk',
        force: false,
      );

      await tester.pumpWidget(_buildApp());
      await tester.pumpAndSettle();

      final row = find.byKey(const Key('about-check-update'));
      Finder rowText(String text) =>
          find.descendant(of: row, matching: find.text(text));

      await tester.tap(row);
      // 弹窗打开期间 checking 仍为 true（防重复弹窗），底层转圈使 pumpAndSettle 超时，
      // 这里按固定帧推进转场动画。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('发现新版本'), findsOneWidget);

      await tester.tap(find.text('稍后提醒'));
      await tester.pumpAndSettle();
      expect(rowText('发现新版本 v9.9.9'), findsOneWidget);
      expect(rowText('已经是最新版本了'), findsNothing);

      // 静默检查同样刷新状态；版本与当前一致时恢复「已经是最新版本了」。
      latestTag = 'v1.4.0';
      final context = tester.element(find.byType(AboutPage));
      await checkAppUpdate(context, silent: true);
      await tester.pumpAndSettle();
      expect(rowText('发现新版本 v9.9.9'), findsNothing);
      expect(rowText('已经是最新版本了'), findsOneWidget);
    },
  );

  testWidgets('平板横屏 1194×834 关于页按 312:2091 居中品牌与双卡且保留入口', (tester) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    final leftCard = find
        .ancestor(of: find.text('检查更新'), matching: find.byType(Container))
        .first;
    final rightCard = find
        .ancestor(of: find.text('GitHub 仓库'), matching: find.byType(Container))
        .first;
    expect(tester.getSize(leftCard).width, closeTo(561, 0.5));
    expect(tester.getTopLeft(leftCard).dx, closeTo(24, 0.5));
    expect(tester.getSize(rightCard).width, closeTo(561, 0.5));
    expect(tester.getTopLeft(rightCard).dx, closeTo(609, 0.5));
    expect(tester.getSize(leftCard).height, lessThan(240));
    expect(find.text('v1.4.0'), findsOneWidget);
    expect(find.text('HW-public/grain_video'), findsOneWidget);
    for (final label in ['问题反馈', '分享应用', '开源许可', '帮助中心', '运行日志']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('生长即进度'), findsOneWidget);
    expect(find.text('© 2026 禾禾影视'), findsOneWidget);

    var calls = 0;
    AppUpdater.debugFetchOverride = () async {
      calls++;
      return null;
    };
    await tester.tap(find.byKey(const Key('about-check-update')));
    await tester.pumpAndSettle();
    expect(calls, 1);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板横屏矮窗口（1066×600）关于页可滚动且入口不丢', (tester) async {
    tester.view.physicalSize = const Size(1066, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('帮助中心'), 120);
    await tester.pumpAndSettle();
    expect(find.text('帮助中心'), findsOneWidget);
    expect(find.text('© 2026 禾禾影视'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
