import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';
import 'package:grain_video/data/db/favorites_repository.dart';
import 'package:grain_video/data/db/follows_repository.dart';
import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/me/pages/favorites_page.dart';
import 'package:grain_video/features/me/pages/watch_history_page.dart';
import 'package:grain_video/features/me/widgets/tablet_poster_cover.dart';

late AppDatabase db;

Widget _app(Widget page) {
  final i18nDelegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  return ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      installedPluginPackagesProvider.overrideWithValue({'pkg'}),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: [
        i18nDelegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh')],
      home: page,
    ),
  );
}

Future<void> _pumpAt(WidgetTester tester, Size size, Widget page) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(page));
  await tester.pumpAndSettle();
}

List<Rect> _coverRects(WidgetTester tester) {
  final f = find.byType(TabletPosterCover);
  return [
    for (var i = 0; i < tester.widgetList(f).length; i++)
      tester.getRect(f.at(i)),
  ];
}

void main() {
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> seedFavorites() async {
    final repo = FavoritesRepository(db);
    final follows = FollowsRepository(db);
    for (var i = 1; i <= 5; i++) {
      await repo.toggle(
        sourcePackage: 'pkg',
        bangumiUrl: 'https://example.com/b$i',
        title: '番剧$i',
      );
    }
    await follows.insertFollow(
      sourcePackage: 'pkg',
      bangumiUrl: 'https://example.com/b1',
      title: '番剧1',
      currentEpisode: 12,
      totalEpisode: 12,
    );
    await follows.insertFollow(
      sourcePackage: 'pkg',
      bangumiUrl: 'https://example.com/b2',
      title: '番剧2',
      currentEpisode: 8,
      totalEpisode: 24,
    );
  }

  testWidgets('收藏平板竖屏 834×1194：4 列 183×244 网格、真实进度徽标、筛选与编辑多选', (tester) async {
    await seedFavorites();
    await _pumpAt(tester, const Size(834, 1194), const FavoritesPage());

    expect(find.text('全部 5'), findsOneWidget);
    expect(find.text('追更中 4'), findsOneWidget);
    expect(find.text('已完结 1'), findsOneWidget);
    expect(find.text('看到 8/24 集'), findsOneWidget);
    expect(find.text('已完结'), findsOneWidget);
    expect(find.text('收藏数据仅保存在本机'), findsOneWidget);

    final rects = _coverRects(tester);
    expect(rects.length, 5);
    expect(rects.first.width, closeTo(183, 0.5));
    expect(rects.first.height, closeTo(244, 0.5));
    final row1 = rects
        .where((r) => (r.top - rects.first.top).abs() < 1)
        .toList();
    expect(row1.length, 4);
    expect(row1.map((r) => r.left.round()).toList(), [24, 225, 426, 627]);

    // 筛选「已完结」只剩 1 张卡，切回「全部」恢复 5 张。
    await tester.tap(find.text('已完结 1'));
    await tester.pumpAndSettle();
    expect(_coverRects(tester).length, 1);
    await tester.tap(find.text('全部 5'));
    await tester.pumpAndSettle();
    expect(_coverRects(tester).length, 5);

    // 编辑多选：选中前两张卡，删除后库内只剩 3 部。
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TabletPosterCover).at(0));
    await tester.pump();
    await tester.tap(find.byType(TabletPosterCover).at(1));
    await tester.pumpAndSettle();
    expect(find.text('删除(2)'), findsOneWidget);
    await tester.tap(find.text('删除(2)'));
    await tester.pumpAndSettle();
    expect(await FavoritesRepository(db).list(), hasLength(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('收藏平板横屏 1194×834 与矮横屏 1066×600：6 列 176×234 且无溢出', (tester) async {
    await seedFavorites();
    await _pumpAt(tester, const Size(1194, 834), const FavoritesPage());
    final rects = _coverRects(tester);
    expect(rects.length, 5);
    expect(rects.first.width, closeTo(176, 0.5));
    expect(rects.first.height, closeTo(234, 0.5));
    expect(tester.takeException(), isNull);

    await _pumpAt(tester, const Size(1066, 600), const FavoritesPage());
    expect(find.byType(TabletPosterCover), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('历史平板竖屏与横屏：分组头、4/6 列封面尺寸、进度线与唯一 Hero tag', (tester) async {
    final repo = WatchHistoryRepository(db);
    for (var i = 1; i <= 7; i++) {
      await repo.saveProgress(
        sourcePackage: 'pkg',
        bangumiUrl: 'https://example.com/h$i',
        title: '历史番剧$i',
        episodeUrl: 'ep-$i',
        episodeTitle: '第 $i 集',
        positionMs: 60000,
        durationMs: 120000,
      );
    }

    await _pumpAt(tester, const Size(834, 1194), const WatchHistoryPage());
    expect(find.text('今天'), findsOneWidget);
    expect(find.text('共 7 条 · 仅保留最近 30 天'), findsOneWidget);
    expect(find.text('清空'), findsOneWidget);
    expect(find.text('历史记录仅保存在本机'), findsOneWidget);
    final pRects = _coverRects(tester);
    expect(pRects.first.width, closeTo(183, 0.5));
    expect(pRects.first.height, closeTo(244, 0.5));
    expect(pRects.where((r) => (r.top - pRects.first.top).abs() < 1).length, 4);
    expect(find.textContaining('看到 01:00'), findsWidgets);
    expect(tester.takeException(), isNull);

    await _pumpAt(tester, const Size(1194, 834), const WatchHistoryPage());
    final lRects = _coverRects(tester);
    expect(lRects.first.width, closeTo(176, 0.5));
    expect(lRects.first.height, closeTo(204, 0.5));
    expect(lRects.map((r) => r.left.round()).take(6).toList(), [
      24,
      218,
      412,
      606,
      800,
      994,
    ]);
    expect(lRects[6].left.round(), 24);
    final covers = tester.widgetList<TabletPosterCover>(
      find.byType(TabletPosterCover),
    );
    expect(covers.length, 7);
    expect(covers.every((w) => w.heroTag.isEmpty), isTrue);
    expect(covers.every((w) => w.progress == 0.5), isTrue);
    expect(tester.takeException(), isNull);

    await _pumpAt(tester, const Size(1066, 600), const WatchHistoryPage());
    expect(find.byType(WatchHistoryPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('历史平板点「清空」弹确认框，确认后清空数据库', (tester) async {
    await WatchHistoryRepository(db).saveProgress(
      sourcePackage: 'pkg',
      bangumiUrl: 'https://example.com/h1',
      title: '历史番剧1',
      episodeUrl: 'ep-1',
      positionMs: 10000,
      durationMs: 60000,
    );
    await _pumpAt(tester, const Size(1194, 834), const WatchHistoryPage());
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.text('清空').last);
    await tester.pumpAndSettle();
    expect(await WatchHistoryRepository(db).recent(), isEmpty);
    expect(tester.takeException(), isNull);
  });
}
