import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/features/me/pages/logs_page.dart';
import 'package:grain_video/features/me/routes.dart';
import 'package:grain_video/router.dart';

Widget _buildApp() {
  final i18nDelegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  return MaterialApp.router(
    theme: AppTheme.light(),
    routerConfig: buildAppRouter(initialLocation: MeRoutes.logs),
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
  setUp(() {
    AppLogger.clear();
    AppLogger.i('download', '#8 hls: 4103 segments, aes-128 encrypted');
    AppLogger.w('player', 'preload next episode failed: timeout after 3000ms');
    AppLogger.e(
      'download',
      '#8 failed: segment #3 not ts/mp4 (head 0xa9)\n  at HttpDataSource.open -> retry 3/3 exhausted',
    );
    AppLogger.e('plugin', '360zy latest trap: fuel exhausted');
  });

  testWidgets('logs page renders design sections, counts and rows', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    expect(find.byType(LogsPage), findsOneWidget);
    expect(find.text('运行日志'), findsOneWidget);
    expect(find.text('搜索日志关键词、模块或错误码…'), findsOneWidget);

    expect(find.text('全部 4'), findsOneWidget);
    expect(find.text('信息 1'), findsOneWidget);
    expect(find.text('警告 1'), findsOneWidget);
    expect(find.text('错误 2'), findsOneWidget);

    expect(find.text('download'), findsNWidgets(3));
    expect(find.text('player'), findsNWidgets(2));
    expect(find.text('plugin'), findsNWidgets(2));
    expect(find.text('自动滚动'), findsOneWidget);
    final toggle = tester.widget<Semantics>(
      find
          .ancestor(
            of: find.byKey(const Key('logs-auto-scroll-toggle')),
            matching: find.byType(Semantics),
          )
          .first,
    );
    expect(toggle.properties.toggled, isTrue);

    expect(find.text('时间'), findsOneWidget);
    expect(find.text('级别'), findsOneWidget);
    expect(find.text('模块'), findsOneWidget);
    expect(find.text('ERROR'), findsNWidgets(2));
    expect(find.text('WARN'), findsOneWidget);
    expect(find.text('INFO'), findsOneWidget);
    expect(find.textContaining('retry 3/3 exhausted'), findsOneWidget);
    expect(find.text('已显示 4 / 4 条 · 日志仅保留最近 7 天'), findsOneWidget);
    expect(find.text('清空日志'), findsOneWidget);
    expect(find.text('导出分享'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search filters by keyword or module and shows empty state', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('logs-search-clear')), findsNothing);

    await tester.enterText(find.byType(TextField), '0xa9');
    await tester.pump();
    expect(find.text('已显示 1 / 4 条 · 日志仅保留最近 7 天'), findsOneWidget);
    expect(find.text('ERROR'), findsOneWidget);
    expect(find.text('INFO'), findsNothing);

    await tester.tap(find.byKey(const Key('logs-search-clear')));
    await tester.pump();
    expect(find.byKey(const Key('logs-search-clear')), findsNothing);
    expect(find.text('已显示 4 / 4 条 · 日志仅保留最近 7 天'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'plugin');
    await tester.pump();
    expect(find.text('已显示 1 / 4 条 · 日志仅保留最近 7 天'), findsOneWidget);
    expect(find.textContaining('360zy latest trap'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '不存在的错误码');
    await tester.pump();
    expect(find.text('已显示 0 / 4 条 · 日志仅保留最近 7 天'), findsOneWidget);
    expect(find.text('没有匹配的日志'), findsOneWidget);
  });

  testWidgets('level and module chips filter entries and update count', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('错误 2'));
    await tester.pump();
    expect(find.text('已显示 2 / 4 条 · 日志仅保留最近 7 天'), findsOneWidget);
    expect(find.text('INFO'), findsNothing);
    expect(find.text('WARN'), findsNothing);

    await tester.tap(find.text('plugin').first);
    await tester.pump();
    expect(find.text('已显示 1 / 4 条 · 日志仅保留最近 7 天'), findsOneWidget);
    expect(find.text('ERROR'), findsOneWidget);

    await tester.tap(find.text('全部').last);
    await tester.pump();
    expect(find.text('已显示 2 / 4 条 · 日志仅保留最近 7 天'), findsOneWidget);

    await tester.tap(find.byKey(const Key('logs-auto-scroll-toggle')));
    await tester.pump(const Duration(milliseconds: 300));
    final toggle = tester.widget<Semantics>(
      find
          .ancestor(
            of: find.byKey(const Key('logs-auto-scroll-toggle')),
            matching: find.byType(Semantics),
          )
          .first,
    );
    expect(toggle.properties.toggled, isFalse);
  });

  testWidgets('keyboard inset does not push the bottom card upward', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(find.text('清空日志')).dy;

    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    final after = tester.getTopLeft(find.text('清空日志')).dy;
    expect(after, before);
  });

  testWidgets('clear asks for confirmation and empties the log list', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('清空日志'));
    await tester.pumpAndSettle();
    expect(find.text('清空运行日志？'), findsOneWidget);
    expect(find.text('将删除内存与本地保存的全部日志，且无法恢复。'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('已显示 4 / 4 条 · 日志仅保留最近 7 天'), findsOneWidget);

    await tester.tap(find.text('清空日志'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(Dialog), matching: find.text('清空日志')),
    );
    await tester.pumpAndSettle();
    expect(find.text('已显示 0 / 0 条 · 日志仅保留最近 7 天'), findsOneWidget);
    expect(find.text('暂无日志'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板横屏 1194×834 运行日志按 312:2090 表头列对齐与筛选合并卡', (tester) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();

    // 表头四列 x：页面边距 24 + 卡内边距 20 = 44，依次 +128/+92/+108。
    expect(tester.getTopLeft(find.text('时间')).dx, closeTo(44, 0.5));
    expect(tester.getTopLeft(find.text('级别')).dx, closeTo(172, 0.5));
    expect(tester.getTopLeft(find.text('模块')).dx, closeTo(264, 0.5));
    expect(tester.getTopLeft(find.text('日志内容')).dx, closeTo(372, 0.5));
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('已显示 4 / 4 条 · 日志仅保留最近 7 天'), findsOneWidget);
    expect(tester.getBottomLeft(find.text('清空日志')).dy, lessThanOrEqualTo(834));

    await tester.tap(find.text('错误 2'));
    await tester.pumpAndSettle();
    expect(find.text('已显示 2 / 4 条 · 日志仅保留最近 7 天'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '0xa9');
    await tester.pumpAndSettle();
    expect(find.text('已显示 1 / 4 条 · 日志仅保留最近 7 天'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板横屏矮窗口（1066×600）运行日志一屏放下且无溢出', (tester) async {
    tester.view.physicalSize = const Size(1066, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp());
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('清空日志')).dy, lessThanOrEqualTo(600));
    expect(tester.getBottomLeft(find.text('导出分享')).dy, lessThanOrEqualTo(600));
    expect(tester.takeException(), isNull);
  });
}
