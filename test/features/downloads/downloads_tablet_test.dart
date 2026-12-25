import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:grain_video/core/constants/download_status.dart';
import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';
import 'package:grain_video/data/db/downloads_repository.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/downloads/pages/downloads_page.dart';

Future<void> _pumpAt(WidgetTester tester, AppDatabase db, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final i18nDelegate = FlutterI18nDelegate(
    translationLoader: FileTranslationLoader(
      basePath: 'assets/l10n',
      fallbackFile: 'zh',
      useCountryCode: false,
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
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
        home: const DownloadsPage(),
      ),
    ),
  );
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

void main() {
  testWidgets('下载平板竖屏 834×1194：单列 786 宽任务卡与胶囊筛选', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = DownloadsRepository(db);
    for (var i = 1; i <= 4; i++) {
      await repo.insert(
        sourcePackage: 'pkg',
        bangumiUrl: 'https://example.com/1',
        episodeUrl: 'ep-$i',
        title: '下载番剧$i',
        episodeTitle: '第 $i 集',
      );
    }

    await _pumpAt(tester, db, const Size(834, 1194));
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('下载中'), findsOneWidget);
    expect(find.text('已完成'), findsOneWidget);
    expect(find.text('下载番剧1'), findsOneWidget);

    final rects = [
      for (var i = 1; i <= 4; i++) tester.getRect(find.text('下载番剧$i')),
    ]..sort((a, b) => a.top.compareTo(b.top));
    for (final r in rects) {
      expect(r.left, closeTo(rects.first.left, 0.5));
    }
    expect(rects[1].top, greaterThan(rects[0].bottom));

    // 切「已完成」：无已完成任务，列表显示空提示。
    await tester.tap(find.text('已完成'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('下载番剧1'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('下载平板横屏 1194×834 与 1066×600：双列卡片、失败重试图标与批量底栏', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = DownloadsRepository(db);
    final failed = await repo.insert(
      sourcePackage: 'pkg',
      bangumiUrl: 'https://example.com/1',
      episodeUrl: 'ep-1',
      title: '失败任务',
      episodeTitle: '第 1 集',
    );
    await repo.updateStatus(
      failed.id,
      DownloadStatus.failed,
      errorMsg: 'offline',
    );
    await repo.insert(
      sourcePackage: 'pkg',
      bangumiUrl: 'https://example.com/2',
      episodeUrl: 'ep-2',
      title: '正常任务',
      episodeTitle: '第 2 集',
    );

    await _pumpAt(tester, db, const Size(1194, 834));
    final t1 = tester.getTopLeft(find.text('失败任务'));
    final t2 = tester.getTopLeft(find.text('正常任务'));
    // 双列排布：两个任务标题同一行 y（允许 1px 误差），x 不同。
    expect((t1.dy - t2.dy).abs(), lessThan(2));
    expect((t1.dx - t2.dx).abs(), greaterThan(300));
    expect(find.byIcon(Icons.refresh), findsOneWidget);
    expect(find.text('全部暂停'), findsOneWidget);
    expect(find.text('开始全部'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.refresh));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(tester.takeException(), isNull);

    await _pumpAt(tester, db, const Size(1066, 600));
    expect(find.byType(DownloadsPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('下载平板卡失败态不重复状态文案、横屏显示失败原因、暂停卡可点卡片主体', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = DownloadsRepository(db);
    final failed = await repo.insert(
      sourcePackage: 'pkg',
      bangumiUrl: 'https://example.com/1',
      episodeUrl: 'ep-f',
      title: '失败任务',
      episodeTitle: '第 1 集',
    );
    await repo.updateStatus(
      failed.id,
      DownloadStatus.failed,
      errorMsg: 'offline',
    );
    final paused = await repo.insert(
      sourcePackage: 'pkg',
      bangumiUrl: 'https://example.com/2',
      episodeUrl: 'ep-p',
      title: '暂停零字节',
      episodeTitle: '第 2 集',
    );
    await repo.updateStatus(paused.id, DownloadStatus.paused);

    final cs = AppTheme.light().colorScheme;
    final danger = AppTokens.danger;

    await _pumpAt(tester, db, const Size(834, 1194));
    final failText = find.text('失败任务');
    final cardInkWell = find
        .ancestor(of: failText, matching: find.byType(InkWell))
        .first;
    final pauseInkWell = find
        .ancestor(of: find.text('暂停零字节'), matching: find.byType(InkWell))
        .first;
    expect(tester.widget<InkWell>(pauseInkWell).onTap, isNotNull);
    expect(tester.widget<InkWell>(cardInkWell).onTap, isNotNull);
    // 竖屏失败卡：只有底部状态行是红色（副标题不再重复一遍失败原因）。
    final portraitRedTexts = tester
        .widgetList<Text>(find.byType(Text))
        .where((t) => t.style?.color == danger)
        .length;
    expect(portraitRedTexts, 1);

    await _pumpAt(tester, db, const Size(1194, 834));
    final landscapeRedTexts = tester
        .widgetList<Text>(find.byType(Text))
        .where((t) => t.style?.color == danger)
        .length;
    expect(landscapeRedTexts, 1, reason: '横屏失败卡底部显示唯一一条失败原因');
    final retryButtons = find.byTooltip('重试');
    expect(retryButtons, findsOneWidget);
    expect(find.byTooltip('继续'), findsOneWidget);
    expect(cs.surface, isNotNull);
  });
}
