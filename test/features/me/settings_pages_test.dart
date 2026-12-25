import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/services/proxy_service.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';
import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/features/me/pages/appearance_page.dart';
import 'package:grain_video/features/me/pages/cache_clear_page.dart';
import 'package:grain_video/features/me/pages/network_proxy_page.dart';
import 'package:grain_video/features/me/routes.dart';
import 'package:grain_video/features/me/widgets/cache_row.dart';
import 'package:grain_video/features/me/widgets/theme_preview_card.dart';
import 'package:grain_video/router.dart';

late AppDatabase db;

List<LocalizationsDelegate<dynamic>> _localizationsDelegates() {
  final i18nDelegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  return [
    i18nDelegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ];
}

Widget _buildApp({String initialLocation = MeRoutes.settingsCache}) {
  return ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: MaterialApp.router(
      theme: AppTheme.light(),
      routerConfig: buildAppRouter(initialLocation: initialLocation),
      localizationsDelegates: _localizationsDelegates(),
      supportedLocales: const [Locale('zh')],
    ),
  );
}

void _resetSettings() {
  AppSettings.paletteName = 'mint';
  AppSettings.themeMode = ThemeMode.light;
  AppSettings.fontScaleIndex = 1;
  AppSettings.proxyEnabled = false;
  AppSettings.proxyMode = 'http';
  AppSettings.proxyHost = '';
  AppSettings.proxyPort = 0;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _resetSettings();
    ProxyService.update('direct', '', 0);
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    _resetSettings();
    ProxyService.update('direct', '', 0);
    await db.close();
  });

  testWidgets(
    'cache clear page requires confirmation for history and clears it',
    (tester) async {
      await WatchHistoryRepository(db).saveProgress(
        sourcePackage: 'pkg',
        bangumiUrl: 'https://example.com/1',
        title: '番剧',
        episodeUrl: 'ep-1',
        positionMs: 1000,
        durationMs: 2000,
      );

      await tester.pumpWidget(_buildApp());
      await tester.pumpAndSettle();
      expect(find.byType(CacheClearPage), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -140));
      await tester.pumpAndSettle();
      await tester.tap(find.text('播放历史与进度'));
      await tester.pumpAndSettle();
      expect(find.text('已选 1 项 · 预计释放'), findsOneWidget);

      await tester.tap(find.text('清理所选缓存'));
      await tester.pumpAndSettle();
      expect(find.text('同时清空观看历史？'), findsOneWidget);

      // 取消：历史保留，不显示清理完成提示。
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('同时清空观看历史？'), findsNothing);
      expect(find.text('已清理'), findsNothing);
      expect(await WatchHistoryRepository(db).recent(), isNotEmpty);

      // 再次清理并确认：历史被清空。
      await tester.tap(find.text('清理所选缓存'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(find.text('已清理'), findsOneWidget);
      expect(await WatchHistoryRepository(db).recent(), isEmpty);
      // 让 toast 定时器按时销毁，避免测试结束仍有挂起定时器。
      await tester.pump(const Duration(seconds: 3));
      await AppLogger.flush();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'appearance page persists palette, mode and font scale selection',
    (tester) async {
      await tester.pumpWidget(
        _buildApp(initialLocation: MeRoutes.settingsAppearance),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AppearancePage), findsOneWidget);
      expect(find.byType(ThemePreviewCard), findsNWidgets(3));

      // 切换主题色为珊瑚橙：选中卡唯一且 id 持久化。
      await tester.tap(find.text('珊瑚橙 Coral'));
      await tester.pumpAndSettle();
      expect(AppSettings.paletteName, 'coral');
      final selectedCards = tester
          .widgetList<ThemePreviewCard>(find.byType(ThemePreviewCard))
          .where((card) => card.selected)
          .toList();
      expect(selectedCards, hasLength(1));
      expect(selectedCards.single.palette.id, 'coral');

      // 切换显示模式为跟随系统。
      await tester.tap(find.text('跟随系统'));
      await tester.pumpAndSettle();
      expect(AppSettings.themeMode, ThemeMode.system);

      // 字号滑条拖到最左：持久化档位变为 0。
      await tester.drag(find.byType(Slider), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(AppSettings.fontScaleIndex, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('network proxy page saves config and updates proxy directive', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp(initialLocation: MeRoutes.settingsProxy));
    await tester.pumpAndSettle();

    expect(find.byType(NetworkProxyPage), findsOneWidget);
    expect(find.text('代理未开启'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(AppSettings.proxyEnabled, isTrue);
    expect(find.text('代理已开启但未生效，请补全服务器地址与端口'), findsOneWidget);
    expect(ProxyService.directive, 'DIRECT');

    final inputs = find.byType(TextField);
    await tester.enterText(inputs.at(0), '10.0.0.1');
    await tester.enterText(inputs.at(1), '8080');
    await tester.pumpAndSettle();
    expect(find.text('代理已开启 · HTTP 10.0.0.1:8080'), findsOneWidget);
    expect(AppSettings.proxyHost, '10.0.0.1');
    expect(AppSettings.proxyPort, 8080);
    expect(ProxyService.directive, 'PROXY 10.0.0.1:8080');

    await tester.tap(find.text('SOCKS5'));
    await tester.pumpAndSettle();
    expect(AppSettings.proxyMode, 'socks5');
    expect(find.text('代理已开启 · SOCKS5 10.0.0.1:8080'), findsOneWidget);
    expect(ProxyService.directive, 'SOCKS5 10.0.0.1:8080');

    // 关闭开关：配置保留，但代理回落 DIRECT。
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(AppSettings.proxyEnabled, isFalse);
    expect(AppSettings.proxyHost, '10.0.0.1');
    expect(ProxyService.directive, 'DIRECT');
    expect(find.text('代理未开启'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板横屏 1194×834 网络代理按 312:2088 双列排布且可正常配置', (tester) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp(initialLocation: MeRoutes.settingsProxy));
    await tester.pumpAndSettle();

    final leftCard = find
        .ancestor(of: find.text('启用代理'), matching: find.byType(Material))
        .first;
    final rightCard = find
        .ancestor(of: find.text('连接状态'), matching: find.byType(Container))
        .first;
    expect(tester.getSize(leftCard), const Size(700, 430));
    expect(tester.getTopLeft(leftCard).dx, closeTo(24, 0.5));
    expect(tester.getSize(rightCard), const Size(422, 430));
    expect(tester.getTopLeft(rightCard).dx, closeTo(748, 0.5));
    expect(
      tester.getTopLeft(rightCard).dy,
      closeTo(tester.getTopLeft(leftCard).dy, 0.5),
    );
    expect(find.text('代理仅用于扩展的网络请求与在线播放，不会影响本地收藏与历史数据。'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    final inputs = find.byType(TextField);
    await tester.enterText(inputs.at(0), '10.43.28.12');
    await tester.enterText(inputs.at(1), '7890');
    await tester.pumpAndSettle();
    expect(find.text('代理已开启 · HTTP 10.43.28.12:7890'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板横屏矮窗口（1066×600）网络代理双列一屏放下且无溢出', (tester) async {
    tester.view.physicalSize = const Size(1066, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp(initialLocation: MeRoutes.settingsProxy));
    await tester.pumpAndSettle();

    final rightCard = find
        .ancestor(of: find.text('连接状态'), matching: find.byType(Container))
        .first;
    final leftCard = find
        .ancestor(of: find.text('启用代理'), matching: find.byType(Material))
        .first;
    expect(tester.getBottomLeft(leftCard).dy, lessThanOrEqualTo(600));
    expect(tester.getBottomLeft(rightCard).dy, lessThanOrEqualTo(600));
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板横屏 1194×834 外观页按 312:2087 三列排布并可切换主题', (tester) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _buildApp(initialLocation: MeRoutes.settingsAppearance),
    );
    await tester.pumpAndSettle();

    // 卡宽 (1146-48)/3 = 366，间距 24 → 卡 x 为 24/414/804，文字内缩 16 → 40/430/820。
    expect(tester.getTopLeft(find.text('薄荷绿 Mint')).dx, closeTo(40, 0.5));
    expect(tester.getTopLeft(find.text('粉橘 Sakura')).dx, closeTo(430, 0.5));
    expect(tester.getTopLeft(find.text('珊瑚橙 Coral')).dx, closeTo(820, 0.5));
    // 显示模式文字 x = 卡起点 + 108。
    expect(tester.getTopLeft(find.text('亮色（推荐）')).dx, closeTo(132, 0.5));
    expect(find.text('紧凑'), findsOneWidget);
    expect(find.text('直角 0'), findsOneWidget);

    await tester.tap(find.text('粉橘 Sakura'));
    await tester.pumpAndSettle();
    expect(AppSettings.paletteName, 'sakura');
    await tester.tap(find.text('跟随系统'));
    await tester.pumpAndSettle();
    expect(AppSettings.themeMode, ThemeMode.system);
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板横屏矮窗口（1066×600）外观页可滚动且不溢出', (tester) async {
    tester.view.physicalSize = const Size(1066, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _buildApp(initialLocation: MeRoutes.settingsAppearance),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('圆角'), 120);
    await tester.pumpAndSettle();
    expect(find.text('圆角'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板横屏 1194×834 缓存清理按 312:2089 左右双列且勾选联动', (tester) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp(initialLocation: MeRoutes.settingsCache));
    await tester.pumpAndSettle();

    final leftCard = find
        .ancestor(of: find.text('存储概览'), matching: find.byType(Container))
        .first;
    final listCard = find
        .ancestor(of: find.text('封面与海报'), matching: find.byType(Container))
        .first;
    expect(tester.getSize(leftCard).width, closeTo(396, 0.5));
    expect(tester.getTopLeft(leftCard).dx, closeTo(24, 0.5));
    expect(tester.getSize(listCard).width, closeTo(726, 0.5));
    expect(tester.getTopLeft(listCard).dx, closeTo(444, 0.5));
    expect(tester.getTopLeft(find.text('存储概览')).dx, closeTo(48, 0.5));
    expect(find.textContaining('离线剧集占用'), findsOneWidget);
    expect(find.text('管理下载 →'), findsOneWidget);

    bool historyChecked() => tester
        .widget<CacheRow>(find.widgetWithText(CacheRow, '播放历史与进度'))
        .checked;
    expect(historyChecked(), isFalse);
    await tester.tap(find.text('播放历史与进度'));
    await tester.pumpAndSettle();
    expect(historyChecked(), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板横屏矮窗口（1066×600）缓存清理左右列一屏放下无需滚动', (tester) async {
    tester.view.physicalSize = const Size(1066, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildApp(initialLocation: MeRoutes.settingsCache));
    await tester.pumpAndSettle();
    final leftCard = find
        .ancestor(of: find.text('存储概览'), matching: find.byType(Container))
        .first;
    expect(tester.getBottomLeft(leftCard).dy, lessThanOrEqualTo(600));
    expect(find.text('清理所选缓存'), findsOneWidget);
    expect(
      tester.getBottomLeft(find.text('清理所选缓存')).dy,
      lessThanOrEqualTo(600),
    );
    expect(
      tester.getBottomLeft(find.text('管理下载 →')).dy,
      lessThanOrEqualTo(600),
    );
    expect(tester.takeException(), isNull);
  });
}
