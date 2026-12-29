import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/features/home/widgets/continue_watching_section.dart';
import 'package:grain_video/features/home/providers/home_providers.dart';

void main() {
  WatchHistory history(int id) => WatchHistory(
    id: id,
    sourcePackage: 'com.example.fake',
    bangumiUrl: 'https://example.com/$id',
    title: '一个标题很长很长的测试番剧第 $id 部',
    // 空封面走无网络分支（渐变底 + 占位海报），测试不加载图片。
    cover: '',
    episodeUrl: 'ep-$id',
    episodeTitle: '第 $id 集',
    episodeIndex: -1,
    positionMs: 90000,
    durationMs: 600000,
    updatedAt: DateTime(2026, 11, 20),
  );

  Widget harness(List<WatchHistory> items, {double textScale = 1.0}) {
    final i18nDelegate = FlutterI18nDelegate(
      translationLoader: FileTranslationLoader(
        basePath: 'assets/l10n',
        fallbackFile: 'zh',
        useCountryCode: false,
      ),
    );
    return ProviderScope(
      overrides: [
        recentWatchProvider.overrideWith((ref) async => items),
        followsProvider.overrideWith((ref) async => []),
      ],
      child: MaterialApp(
        localizationsDelegates: [
          i18nDelegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('zh')],
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: const Scaffold(
              body: Center(child: ContinueWatchingSection()),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('多条历史 → 轮播 PageView + 等量指示点', (tester) async {
    await tester.pumpWidget(harness([history(1), history(2), history(3)]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(PageView), findsOneWidget);
    final dots = find.byKey(const ValueKey('cw-dots'));
    expect(dots, findsOneWidget);
    // 三页 → 三个点（指示点区只有圆点 Container，无其它 Container）。
    expect(
      find.descendant(of: dots, matching: find.byType(Container)),
      findsNWidgets(3),
    );
  });

  testWidgets('2 倍字号下 hero 卡无 RenderFlex overflow', (tester) async {
    await tester.pumpWidget(harness([history(1), history(2)], textScale: 2.0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(PageView), findsOneWidget);
    // FittedBox 兜住文字溢出：渲染异常必须为空。
    expect(tester.takeException(), isNull);
  });
}
