import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/widgets/sliver_poster_grid.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/home/providers/home_feed_providers.dart';
import 'package:grain_video/features/home/providers/home_tab.dart';
import 'package:grain_video/features/home/widgets/home_feed_section.dart';
import 'package:grain_video/features/home/widgets/home_tab_bar.dart';

class _FakeManager extends PluginManager {
  _FakeManager({
    required this.entries,
    this.latest,
    this.category,
    this.categorySupport,
  });

  final List<PluginEntry> entries;
  final Future<List<BangumiItem>> Function(String package)? latest;
  final Future<List<BangumiItem>> Function(String package, String category)?
  category;
  final bool Function(PluginEntry entry)? categorySupport;

  @override
  List<PluginEntry> build() => entries;

  @override
  bool supportsCategory(PluginEntry entry) =>
      categorySupport?.call(entry) ?? true;

  @override
  Future<List<BangumiItem>> callLatest(
    PluginEntry entry,
    int page, {
    Duration timeout = PluginManager.defaultTimeout,
  }) async {
    return latest?.call(entry.info.package) ?? const [];
  }

  @override
  Future<List<BangumiItem>> callCategory(
    PluginEntry entry,
    String category,
    int page, {
    Duration timeout = PluginManager.defaultTimeout,
  }) async {
    return this.category?.call(entry.info.package, category) ?? const [];
  }
}

Future<PluginEntry> _entry(String package) async {
  final dir = await Directory.systemTemp.createTemp('grain_home_feed_');
  addTearDown(() => dir.delete(recursive: true));
  final file = File('${dir.path}/plugin.json');
  await file.writeAsString(
    jsonEncode({
      'schema': 1,
      'id': package,
      'name': package,
      'version': '1.0.0',
      'package': package,
      'type': 'bangumi',
      'lang': 'zh',
      'base': 'https://example.com',
    }),
  );
  return PluginEntry.load(file.path);
}

BangumiItem _item(String title) =>
    BangumiItem.fromJson({'cover': '', 'title': title, 'url': 'u/$title'})!;

Widget _app(List<Widget> slivers, List<Override> overrides) {
  return ProviderScope(
    overrides: overrides,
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
      home: Scaffold(body: CustomScrollView(slivers: slivers)),
    ),
  );
}

void _tallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  test('推荐 Tab：各源 latest 交错合并成一块网格', () async {
    final a = await _entry('a.ts');
    final b = await _entry('b.ts');
    final container = ProviderContainer(
      overrides: [
        pluginManagerProvider.overrideWith(
          () => _FakeManager(
            entries: [a, b],
            latest: (pkg) async => switch (pkg) {
              'a.ts' => [_item('A1'), _item('A2')],
              _ => [_item('B1')],
            },
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final feed = await container.read(
      homeFeedProvider(HomeTab.recommend).future,
    );
    expect(feed.map((f) => '${f.package}:${f.item.title}'), [
      'a.ts:A1',
      'b.ts:B1',
      'a.ts:A2',
    ]);
  });

  test('电影 Tab：调用各源 category，跳过不支持分类的源', () async {
    final a = await _entry('a.ts');
    final b = await _entry('b.ts');
    final called = <String>[];
    final container = ProviderContainer(
      overrides: [
        pluginManagerProvider.overrideWith(
          () => _FakeManager(
            entries: [a, b],
            categorySupport: (e) => e.info.package != 'b.ts',
            category: (pkg, cat) async {
              called.add('$pkg:$cat');
              return [_item('$pkg-$cat-1')];
            },
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final feed = await container.read(homeFeedProvider(HomeTab.movie).future);
    expect(called, ['a.ts:电影']);
    expect(feed.single.package, 'a.ts');
    expect(feed.single.item.title, 'a.ts-电影-1');
  });

  test('单源失败不牵连同屏其它源；全部失败抛首个错误', () async {
    final ok = await _entry('ok.ts');
    final bad = await _entry('bad.ts');
    final container = ProviderContainer(
      overrides: [
        pluginManagerProvider.overrideWith(
          () => _FakeManager(
            entries: [ok, bad],
            latest: (pkg) async {
              if (pkg == 'bad.ts') throw StateError('boom');
              return [_item('OK1')];
            },
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final feed = await container.read(
      homeFeedProvider(HomeTab.recommend).future,
    );
    expect(feed.single.item.title, 'OK1');

    final allBad = ProviderContainer(
      overrides: [
        pluginManagerProvider.overrideWith(
          () => _FakeManager(
            entries: [bad],
            latest: (pkg) async => throw StateError('boom'),
          ),
        ),
      ],
    );
    addTearDown(allBad.dispose);
    await expectLater(
      allBad.read(homeFeedProvider(HomeTab.recommend).future),
      throwsA(isA<StateError>()),
    );
  });

  test('无支持该分类的源：返回空表（空态由页面呈现）', () async {
    final a = await _entry('a.ts');
    final container = ProviderContainer(
      overrides: [
        pluginManagerProvider.overrideWith(
          () => _FakeManager(entries: [a], categorySupport: (_) => false),
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(
      await container.read(homeFeedProvider(HomeTab.variety).future),
      isEmpty,
    );
  });

  testWidgets('Tab 条渲染三项，选中项带指示条；点选切换 Tab', (tester) async {
    _tallViewport(tester);
    final a = (await tester.runAsync(() => _entry('a.ts')))!;
    await tester.pumpWidget(
      _app(
        const [SliverToBoxAdapter(child: HomeTabBar()), HomeFeedSection()],
        [
          pluginManagerProvider.overrideWith(
            () => _FakeManager(
              entries: [a],
              latest: (_) async => [_item('R1')],
              category: (_, cat) async => [_item('C-$cat')],
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('推荐'), findsOneWidget);
    expect(find.text('电影'), findsOneWidget);
    expect(find.text('综艺'), findsOneWidget);
    expect(find.text('R1'), findsOneWidget);

    Color? indicatorColor(String key) {
      final box = tester.widget<Container>(find.byKey(ValueKey(key)));
      return (box.decoration as BoxDecoration?)?.color;
    }

    // 默认选中推荐：其指示条有底色，其余透明。
    expect(indicatorColor('home-tab-indicator-recommend'), isNotNull);
    expect(
      indicatorColor('home-tab-indicator-recommend'),
      isNot(Colors.transparent),
    );
    expect(indicatorColor('home-tab-indicator-movie'), Colors.transparent);

    await tester.tap(find.byKey(const ValueKey('home-tab-movie')));
    await tester.pumpAndSettle();
    expect(
      indicatorColor('home-tab-indicator-movie'),
      isNot(Colors.transparent),
    );
    expect(indicatorColor('home-tab-indicator-recommend'), Colors.transparent);
    expect(find.text('C-电影'), findsOneWidget);
  });

  testWidgets('聚合流是懒构建 sliver 网格（非 shrinkWrap 嵌套）', (tester) async {
    _tallViewport(tester);
    final a = (await tester.runAsync(() => _entry('a.ts')))!;
    await tester.pumpWidget(
      _app(
        const [SliverToBoxAdapter(child: HomeTabBar()), HomeFeedSection()],
        [
          pluginManagerProvider.overrideWith(
            () => _FakeManager(
              entries: [a],
              latest: (_) async => [_item('A1'), _item('A2')],
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SliverPosterGrid), findsOneWidget);
    expect(find.text('A1'), findsOneWidget);
    expect(find.text('A2'), findsOneWidget);
  });

  testWidgets('聚合全空时显示分类空态文案', (tester) async {
    _tallViewport(tester);
    final a = (await tester.runAsync(() => _entry('a.ts')))!;
    await tester.pumpWidget(
      _app(
        const [SliverToBoxAdapter(child: HomeTabBar()), HomeFeedSection()],
        [
          pluginManagerProvider.overrideWith(
            () => _FakeManager(entries: [a], latest: (_) async => const []),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(HomeTabBar));
    expect(
      find.text(FlutterI18n.translate(ctx, 'home.feedEmpty')),
      findsOneWidget,
    );
  });

  testWidgets('平板竖屏：Tab/网格左右内边距 24、间距 12（对齐 286:4）', (tester) async {
    tester.view.physicalSize = const Size(834, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final a = (await tester.runAsync(() => _entry('a.ts')))!;
    await tester.pumpWidget(
      _app(
        const [SliverToBoxAdapter(child: HomeTabBar()), HomeFeedSection()],
        [
          pluginManagerProvider.overrideWith(
            () => _FakeManager(
              entries: [a],
              latest: (_) async => [_item('A1'), _item('A2')],
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('推荐')).dx, 24);
    final grid = tester.widget<SliverPosterGrid>(find.byType(SliverPosterGrid));
    expect(grid.padding.left, 24);
    expect(grid.padding.right, 24);
    expect(grid.crossAxisSpacing, 12);
  });
}
