import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/core/widgets/app_bottom_nav.dart';
import 'package:grain_video/core/widgets/app_floating_nav_rail.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';
import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/me/pages/me_page.dart';
import 'package:grain_video/features/me/routes.dart';
import 'package:grain_video/features/me/widgets/me_landscape_body.dart';
import 'package:grain_video/router.dart';

late AppDatabase db;

Widget _buildApp({List<dynamic> overrides = const []}) {
  final i18nDelegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  return ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db), ...overrides],
    child: MaterialApp.router(
      theme: AppTheme.light(),
      routerConfig: buildAppRouter(initialLocation: MeRoutes.page),
      localizationsDelegates: [
        i18nDelegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh')],
    ),
  );
}

Future<void> _pumpAt(
  WidgetTester tester,
  Size size, {
  bool seed = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  if (seed) {
    await WatchHistoryRepository(db).saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'https://example.com/1',
      title: '测试番剧',
      episodeUrl: 'ep-1',
      episodeTitle: '第 1 集',
      positionMs: 60000,
      durationMs: 120000,
    );
  }
  await tester.pumpWidget(
    _buildApp(
      overrides: [
        installedPluginPackagesProvider.overrideWithValue({'pkg'}),
      ],
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  testWidgets('平板横屏 1194×834 显示双栏「我的」，接真实历史与统计且无溢出', (tester) async {
    await _pumpAt(tester, const Size(1194, 834), seed: true);
    expect(find.byType(MePage), findsOneWidget);
    expect(find.byType(MeLandscapeBody), findsOneWidget);
    expect(find.byType(AppFloatingNavRail), findsOneWidget);
    expect(find.byType(AppBottomNav), findsNothing);
    for (final label in [
      '本地账号 · 数据仅存本机',
      '继续观看',
      '测试番剧',
      '第 1 集',
      '已观看 50%',
      '继续播放',
      '通用与设置',
      '本地数据保护',
      '离线下载',
      '数据概览',
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(
      find.descendant(
        of: find.byType(MeLandscapeBody),
        matching: find.text('运行日志'),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);

    // 下方两张卡底边对齐，且隐私卡保持紧凑自然高度不被拉高。
    final cwCard = find
        .ancestor(of: find.text('继续播放'), matching: find.byType(Material))
        .at(1);
    final privacyCard = find
        .ancestor(of: find.text('本地数据保护'), matching: find.byType(Container))
        .first;
    expect(
      tester.getBottomLeft(privacyCard).dy,
      closeTo(tester.getBottomLeft(cwCard).dy, 0.5),
    );
    expect(tester.getSize(privacyCard).height, lessThan(150));
  });

  testWidgets('平板横屏矮窗口（1066×600）一屏放下且标题对齐、无溢出', (tester) async {
    await _pumpAt(tester, const Size(1066, 600), seed: true);
    expect(find.byType(MeLandscapeBody), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 不滚动即可看到左栏继续播放、右栏关于与底部隐私卡，且右下内容底边在屏幕内。
    expect(find.text('继续播放'), findsOneWidget);
    for (final text in ['继续播放', '关于', '本地数据保护']) {
      expect(
        tester.getBottomLeft(find.text(text)).dy,
        lessThanOrEqualTo(600),
        reason: text,
      );
      expect(
        tester.getTopLeft(find.text(text)).dy,
        greaterThan(0),
        reason: text,
      );
    }
    // 「数据概览」与「通用与设置」顶部对齐。
    expect(
      tester.getTopLeft(find.text('数据概览')).dy,
      closeTo(tester.getTopLeft(find.text('通用与设置')).dy, 0.5),
    );
  });

  testWidgets('平板横屏无历史时显示空态占位，不伪造观看数据', (tester) async {
    await _pumpAt(tester, const Size(1024, 768));
    expect(find.text('继续播放'), findsNothing);
    expect(find.text('还没有观看记录'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板竖屏仍走原单列竖屏「我的」', (tester) async {
    await _pumpAt(tester, const Size(834, 1194), seed: true);
    expect(find.byType(MeLandscapeBody), findsNothing);
    expect(find.byType(AppBottomNav), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('iPad Pro 横屏 1366×1024 外壳与「我的」同为横屏侧导版', (tester) async {
    await _pumpAt(tester, const Size(1366, 1024));
    expect(find.byType(MeLandscapeBody), findsOneWidget);
    expect(find.byType(AppBottomNav), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('横屏大手机 915×412 外壳与「我的」同为手机底导版', (tester) async {
    await _pumpAt(tester, const Size(915, 412));
    expect(find.byType(AppBottomNav), findsOneWidget);
    expect(find.byType(AppFloatingNavRail), findsNothing);
    expect(find.byType(MeLandscapeBody), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('iPad Pro 竖屏 1024×1366 外壳用 Rail 且「我的」不崩', (tester) async {
    await _pumpAt(tester, const Size(1024, 1366));
    expect(find.byType(MePage), findsOneWidget);
    expect(find.byType(AppBottomNav), findsNothing);
    expect(find.byType(MeLandscapeBody), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
