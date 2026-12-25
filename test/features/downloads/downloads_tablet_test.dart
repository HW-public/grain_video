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

    final r1 = tester.getRect(find.text('下载番剧1'));
    final r2 = tester.getRect(find.text('下载番剧2'));
    expect(r1.left, closeTo(24 + 64, 1));
    expect(r2.left, closeTo(r1.left, 0.5));
    expect(r2.top, greaterThan(r1.bottom));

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
}
