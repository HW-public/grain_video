import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_bottom_nav.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';
import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/me/pages/appearance_page.dart';
import 'package:grain_video/features/me/pages/cache_clear_page.dart';
import 'package:grain_video/features/me/pages/me_page.dart';
import 'package:grain_video/features/me/pages/watch_history_page.dart';
import 'package:grain_video/features/me/routes.dart';
import 'package:grain_video/features/me/widgets/theme_preview_card.dart';
import 'package:grain_video/features/me/widgets/me_portrait_body.dart';
import 'package:grain_video/features/me/widgets/selected_check_badge.dart';
import 'package:grain_video/features/player/providers/bangumi_providers.dart';
import 'package:grain_video/router.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;

/// 与 lib/app.dart 一致的 i18n 委托（每次新建，避免测试间共享缓存）。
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

late AppDatabase db;

/// 路由用完整外壳（StatefulShellRoute），底部导航由 HeHeAppShell 挂载。
/// 「我的」页分段器读收藏/历史数据库：默认注入内存库，避免测试环境挂起。
Widget _buildApp({
  String? initialLocation,
  // riverpod 3 的 Override 是未导出 sealed 类型，签名只能用 dynamic。
  List<dynamic> overrides = const [],
}) {
  return ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db), ...overrides],
    child: MaterialApp.router(
      theme: AppTheme.light(),
      routerConfig: buildAppRouter(initialLocation: initialLocation),
      localizationsDelegates: _localizationsDelegates(),
      // 只钉 zh：断言用中文硬编码，平台默认 locale 是 en 会加载 en.json。
      supportedLocales: const [Locale('zh')],
    ),
  );
}

void main() {
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  testWidgets('me page 竖屏按 286:316 渲染头部、统计卡、继续观看与五行设置', (tester) async {
    await tester.pumpWidget(_buildApp(initialLocation: MeRoutes.page));
    await tester.pumpAndSettle();

    expect(find.byType(MePage), findsOneWidget);

    // 头部：昵称。
    expect(
      find.text(
        FlutterI18n.translate(
          tester.element(find.byType(MePage)),
          'me.headerName',
        ),
      ),
      findsOneWidget,
    );

    // 三格统计卡：我的收藏 / 观看历史 / 离线下载。
    for (final tab in ['我的收藏', '观看历史', '离线下载']) {
      expect(find.text(tab), findsOneWidget, reason: tab);
    }
    expect(find.text('查看全部'), findsNWidgets(3));

    // 平板竖屏（宽 ≥ 600）设置卡同为五行，不含运行日志。
    for (final label in ['扩展管理', '外观', '网络代理', '缓存清理', '关于']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(
      find.descendant(
        of: find.byType(MePortraitBody),
        matching: find.text('运行日志'),
      ),
      findsNothing,
    );
    expect(find.text('继续观看'), findsOneWidget);
    expect(find.text('数据概览'), findsOneWidget);
    expect(find.text('通用与设置'), findsOneWidget);

    // 底部导航（当前项 = 我的，index 2），由外壳统一挂载。
    expect(find.byType(AppBottomNav), findsOneWidget);
    final nav = tester.widget<AppBottomNav>(find.byType(AppBottomNav));
    expect(nav.currentIndex, 2);

    // 设计稿：薄荷页面底（锚定 MePage 的 Scaffold——外壳另有一个）。
    // 页面底已改走主题：显式取 Theme.scaffoldBackgroundColor，亮色下值不变。
    final scaffold = tester.widget<Scaffold>(
      find.descendant(of: find.byType(MePage), matching: find.byType(Scaffold)),
    );
    expect(scaffold.backgroundColor, AppTheme.light().scaffoldBackgroundColor);
  });

  testWidgets('tapping 历史 entry card opens watch history page', (tester) async {
    await tester.pumpWidget(_buildApp(initialLocation: MeRoutes.page));
    await tester.pumpAndSettle();

    // 新结构（帧 223:28~30）：三格入口卡点击进独立列表页（帧内不再嵌预览）。
    await tester.tap(find.text('观看历史'));
    await tester.pumpAndSettle();

    expect(find.byType(WatchHistoryPage), findsOneWidget);
    // 二级页与扩展管理同待遇：压栈全屏，无底部导航。
    expect(find.byType(AppBottomNav), findsNothing);
    expect(
      find.text(
        FlutterI18n.translate(
          tester.element(find.byType(WatchHistoryPage)),
          'me.emptyHistoryTitle',
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('收藏与观看历史写入后「我的」页计数即时刷新', (tester) async {
    await tester.pumpWidget(
      _buildApp(
        initialLocation: MeRoutes.page,
        overrides: [
          installedPluginPackagesProvider.overrideWithValue({'pkg'}),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('0'), findsNWidgets(2));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MePage)),
    );
    await container
        .read(bangumiActionsProvider)
        .toggleFavorite(
          const BangumiRef(src: 'pkg', url: 'https://example.com/1'),
          const BangumiDetail(
            title: '番剧',
            cover: '',
            description: '',
            episodes: [],
          ),
        );
    await WatchHistoryRepository(db).saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'https://example.com/1',
      title: '番剧',
      episodeUrl: 'ep-1',
      positionMs: 1000,
      durationMs: 2000,
    );
    await tester.pumpAndSettle();

    expect(find.text('1'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机竖屏 390×844 按 21:20 渲染且不含运行日志入口', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await WatchHistoryRepository(db).saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'https://example.com/1',
      title: '测试番剧名称较长时省略',
      episodeUrl: 'ep-1',
      episodeTitle: '第 12 集',
      positionMs: 558000,
      durationMs: 1320000,
    );
    await tester.pumpWidget(
      _buildApp(
        initialLocation: MeRoutes.page,
        overrides: [
          installedPluginPackagesProvider.overrideWithValue({'pkg'}),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MePortraitBody), findsOneWidget);
    expect(tester.takeException(), isNull);
    for (final label in ['扩展管理', '外观', '网络代理', '缓存清理', '关于']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(
      find.descendant(
        of: find.byType(MePortraitBody),
        matching: find.text('运行日志'),
      ),
      findsNothing,
    );

    // 设置行右侧值右对齐：与 chevron 之间仅留 8px，右边缘距屏幕右边 50px（16 边距 + 10 内边距 + 16 箭头 + 8 间距）。
    final valueRight = tester.getTopRight(find.text('未开启')).dx;
    expect(valueRight, closeTo(390 - 50, 1));
  });

  testWidgets('收藏与观看历史页支持空态下拉刷新', (tester) async {
    for (final location in [MeRoutes.favorites, MeRoutes.history]) {
      await tester.pumpWidget(_buildApp(initialLocation: location));
      await tester.pumpAndSettle();

      final scrollable = find.byType(Scrollable);
      expect(scrollable, findsOneWidget, reason: location);
      await tester.drag(scrollable, const Offset(0, 300));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(RefreshIndicator), findsOneWidget, reason: location);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: location);
    }
  });

  testWidgets(
    'cache clear page matches design and toggles category selection',
    (tester) async {
      await WatchHistoryRepository(db).saveProgress(
        sourcePackage: 'pkg',
        bangumiUrl: 'https://example.com/1',
        title: '番剧',
        episodeUrl: 'ep-1',
        positionMs: 1000,
        durationMs: 2000,
      );
      await tester.pumpWidget(
        _buildApp(initialLocation: MeRoutes.settingsCache),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CacheClearPage), findsOneWidget);
      expect(find.text('视频分片缓存'), findsNothing);
      expect(find.text('—'), findsNothing);
      for (final text in [
        '管理应用缓存，释放本地存储空间',
        '智能清理建议',
        '缓存明细',
        '封面与海报',
        '播放历史与进度',
        '建议保留',
        '运行日志与诊断',
        '插件与临时文件',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text('清理所选缓存'), findsOneWidget);

      // 勾选「播放历史与进度」后底部计数从 0 变为 1。
      expect(find.text('已选 0 项 · 预计释放'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -140));
      await tester.pumpAndSettle();
      await tester.tap(find.text('播放历史与进度'));
      await tester.pumpAndSettle();
      expect(find.text('已选 1 项 · 预计释放'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('appearance page shows three theme cards with mint selected', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildApp(initialLocation: MeRoutes.settingsAppearance),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppearancePage), findsOneWidget);
    expect(find.byType(ThemePreviewCard), findsNWidgets(3));
    expect(find.text('个性化禾禾影视的观感'), findsOneWidget);
    expect(find.text('薄荷绿 Mint'), findsOneWidget);
    expect(find.text('粉橘 Sakura'), findsOneWidget);
    expect(find.text('珊瑚橙 Coral'), findsOneWidget);
    expect(find.text('亮色（推荐）'), findsOneWidget);
    expect(find.text('暗色模式更适合夜间观影'), findsOneWidget);
    expect(find.text('紧凑'), findsOneWidget);
    expect(find.text('标准'), findsOneWidget);
    expect(find.text('舒展'), findsOneWidget);
    expect(find.text('圆角'), findsOneWidget);
    expect(find.text('标准 12'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 默认主题（薄荷绿）为唯一选中卡。
    final selectedCards = tester
        .widgetList<ThemePreviewCard>(find.byType(ThemePreviewCard))
        .where((card) => card.selected)
        .toList();
    expect(selectedCards, hasLength(1));
    expect(selectedCards.single.palette.id, AppTokens.defaultPalette.id);

    // 切换显示模式为暗色：暗色卡出现选中对勾，亮色卡取消选中。
    await tester.tap(find.text('暗色'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectedCheckBadge), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    // 字号滑条拖动一档：全局缩放档位更新。
    await tester.drag(find.byType(Slider), const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('network proxy page matches design and updates live status', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    AppSettings.proxyEnabled = false;
    AppSettings.proxyMode = 'http';
    AppSettings.proxyHost = '';
    AppSettings.proxyPort = 0;
    addTearDown(() {
      AppSettings.proxyEnabled = false;
      AppSettings.proxyHost = '';
      AppSettings.proxyPort = 0;
    });

    await tester.pumpWidget(_buildApp(initialLocation: MeRoutes.settingsProxy));
    await tester.pumpAndSettle();

    expect(find.text('为扩展请求与在线播放配置网络代理'), findsOneWidget);
    expect(find.text('连接状态'), findsOneWidget);
    expect(find.text('代理未开启'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('代理已开启但未生效，请补全服务器地址与端口'), findsOneWidget);

    final inputs = find.byType(TextField);
    await tester.enterText(inputs.at(0), '10.0.0.1');
    await tester.enterText(inputs.at(1), '8080');
    await tester.pumpAndSettle();
    expect(find.text('代理已开启 · HTTP 10.0.0.1:8080'), findsOneWidget);

    await tester.tap(find.text('SOCKS5'));
    await tester.pumpAndSettle();
    expect(find.text('代理已开启 · SOCKS5 10.0.0.1:8080'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
