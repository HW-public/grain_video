import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/data/db/database_provider.dart';
import 'package:grain_video/data/db/downloads_repository.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/downloads/pages/downloads_page.dart';
import 'package:grain_video/core/constants/download_status.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;

void main() {
  testWidgets('同番多集共用封面时下载页 Hero tag 仍按行唯一', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = DownloadsRepository(db);
    for (var i = 1; i <= 2; i++) {
      await repo.insert(
        sourcePackage: 'com.example.fake',
        bangumiUrl: 'https://example.com/1',
        episodeUrl: 'ep-$i',
        title: '测试番剧',
        episodeTitle: '第$i集',
        cover: 'https://example.com/same-cover.jpg',
      );
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          // 下载页按已安装插件过滤；测试无 wasm 可装载，显式声明
          // 种子数据所属的包名「已安装」。
          installedPluginPackagesProvider.overrideWithValue({
            'com.example.fake',
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: [
            FlutterI18nDelegate(
              translationLoader: FileTranslationLoader(
                basePath: 'assets/l10n',
                fallbackFile: 'zh',
                useCountryCode: false,
              ),
            ),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('zh')],
          home: const DownloadsPage(),
        ),
      ),
    );
    // 恢复后的暂停任务若总量未知，会显示不确定进度动画，不能用
    // pumpAndSettle（永远等不到静止）；有界泵帧等待首载与 Hero 挂载。
    List<String> tags = const [];
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      tags = tester
          .widgetList<Hero>(find.byType(Hero))
          .map((h) => h.tag)
          .whereType<String>()
          .where((tag) => tag.startsWith('dl:'))
          .toList();
      if (tags.length == 2) break;
    }
    expect(tags, hasLength(2));
    expect(tags.toSet(), hasLength(2), reason: '同屏重复 tag 会让 Hero 动画崩溃');
  });

  testWidgets('失败任务显示刷新重试按钮，点击走续下入口', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = DownloadsRepository(db);
    final row = await repo.insert(
      sourcePackage: 'com.example.fake',
      bangumiUrl: 'https://example.com/1',
      episodeUrl: 'ep-1',
      title: '测试番剧',
      episodeTitle: '第1集',
    );
    await repo.updateStatus(
      row.id,
      DownloadStatus.failed,
      errorMsg: 'network: offline',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          // 下载页按已安装插件过滤；测试无 wasm 可装载，显式声明
          // 种子数据所属的包名「已安装」。
          installedPluginPackagesProvider.overrideWithValue({
            'com.example.fake',
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: [
            FlutterI18nDelegate(
              translationLoader: FileTranslationLoader(
                basePath: 'assets/l10n',
                fallbackFile: 'zh',
                useCountryCode: false,
              ),
            ),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('zh')],
          home: const DownloadsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.refresh), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow), findsNothing);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('空态下拉刷新重新读取下载列表', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          installedPluginPackagesProvider.overrideWithValue({
            'com.example.fake',
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: [
            FlutterI18nDelegate(
              translationLoader: FileTranslationLoader(
                basePath: 'assets/l10n',
                fallbackFile: 'zh',
                useCountryCode: false,
              ),
            ),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('zh')],
          home: const DownloadsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(Scrollable), const Offset(0, 300));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(RefreshIndicator), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
