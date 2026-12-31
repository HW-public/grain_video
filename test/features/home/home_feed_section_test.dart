import 'dart:async';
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
  List<BangumiItem> items(String prefix, int n) => [
    for (var i = 1; i <= n; i++) _item('$prefix$i'),
  ];

  test('推荐 Tab：严格按源顺序，首屏只拉首个源取 10 条，取尽再拉下一个源', () async {
    final a = await _entry('a.ts');
    final b = await _entry('b.ts');
    final called = <String>[];
    final container = ProviderContainer(
      overrides: [
        pluginManagerProvider.overrideWith(
          () => _FakeManager(
            entries: [a, b],
            latest: (pkg) async {
              called.add(pkg);
              return switch (pkg) {
                'a.ts' => items('A', 15),
                _ => items('B', 12),
              };
            },
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final first = await container.read(
      homeFeedProvider(HomeTab.recommend).future,
    );
    expect(first.items, hasLength(10));
    expect(first.items.map((f) => f.item.title), [
      for (var i = 1; i <= 10; i++) 'A$i',
    ]);
    expect(first.items.every((f) => f.package == 'a.ts'), isTrue);
    expect(first.hasMore, isTrue);
    expect(first.loadingMore, isFalse);
    expect(called, ['a.ts']);

    final notifier = container.read(
      homeFeedProvider(HomeTab.recommend).notifier,
    );
    await notifier.loadMore();
    final second = container
        .read(homeFeedProvider(HomeTab.recommend))
        .requireValue;
    // 剩 5 条缓存 + 下一个源前 5 条凑满一批。
    expect(second.items, hasLength(20));
    expect(second.items.sublist(10).map((f) => f.item.title), [
      'A11',
      'A12',
      'A13',
      'A14',
      'A15',
      'B1',
      'B2',
      'B3',
      'B4',
      'B5',
    ]);
    expect(second.items[10].package, 'a.ts');
    expect(second.items[15].package, 'b.ts');
    expect(called, ['a.ts', 'b.ts']);
    expect(second.hasMore, isTrue);

    await notifier.loadMore();
    await notifier.loadMore();
    final exhausted = container
        .read(homeFeedProvider(HomeTab.recommend))
        .requireValue;
    expect(exhausted.items, hasLength(27));
    expect(exhausted.items.last.item.title, 'B12');
    expect(exhausted.hasMore, isFalse);

    // 全部取尽后再触底不再新增、不再请求源。
    await notifier.loadMore();
    final afterEnd = container
        .read(homeFeedProvider(HomeTab.recommend))
        .requireValue;
    expect(afterEnd.items, hasLength(27));
    expect(called, ['a.ts', 'b.ts']);
  });

  test('电影 Tab：跳过不支持分类的源；空结果与失败源自动换下一个', () async {
    final a = await _entry('a.ts');
    final b = await _entry('b.ts');
    final c = await _entry('c.ts');
    final d = await _entry('d.ts');
    final called = <String>[];
    final container = ProviderContainer(
      overrides: [
        pluginManagerProvider.overrideWith(
          () => _FakeManager(
            entries: [a, b, c, d],
            categorySupport: (e) => e.info.package != 'b.ts',
            category: (pkg, cat) async {
              called.add('$pkg:$cat');
              return switch (pkg) {
                'a.ts' => throw StateError('boom-a'),
                'c.ts' => const [],
                _ => items('D', 12),
              };
            },
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final feed = await container.read(homeFeedProvider(HomeTab.movie).future);
    expect(called, ['a.ts:电影', 'c.ts:电影', 'd.ts:电影']);
    expect(feed.items, hasLength(10));
    expect(feed.items.every((f) => f.package == 'd.ts'), isTrue);
    expect(feed.items.first.item.title, 'D1');
  });

  test('全部源失败抛首个错误；无支持该分类的源返回空态', () async {
    final bad = await _entry('bad.ts');
    final a = await _entry('a.ts');
    final container = ProviderContainer(
      overrides: [
        pluginManagerProvider.overrideWith(
          () => _FakeManager(
            entries: [bad],
            latest: (pkg) async => throw StateError('boom'),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await expectLater(
      container.read(homeFeedProvider(HomeTab.recommend).future),
      throwsA(isA<StateError>()),
    );

    final unsupported = ProviderContainer(
      overrides: [
        pluginManagerProvider.overrideWith(
          () => _FakeManager(entries: [a], categorySupport: (_) => false),
        ),
      ],
    );
    addTearDown(unsupported.dispose);
    final empty = await unsupported.read(
      homeFeedProvider(HomeTab.variety).future,
    );
    expect(empty.items, isEmpty);
    expect(empty.hasMore, isFalse);
  });

  test('触底加载中重复 loadMore 幂等：只追加一批不重复请求', () async {
    final a = await _entry('a.ts');
    final b = await _entry('b.ts');
    var bCalls = 0;
    final bGate = Completer<List<BangumiItem>>();
    final container = ProviderContainer(
      overrides: [
        pluginManagerProvider.overrideWith(
          () => _FakeManager(
            entries: [a, b],
            latest: (pkg) {
              if (pkg == 'a.ts') return Future.value(items('A', 10));
              bCalls++;
              return bGate.future;
            },
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final first = await container.read(
      homeFeedProvider(HomeTab.recommend).future,
    );
    expect(first.items, hasLength(10));

    final notifier = container.read(
      homeFeedProvider(HomeTab.recommend).notifier,
    );
    final m1 = notifier.loadMore();
    await Future<void>.value();
    expect(
      container
          .read(homeFeedProvider(HomeTab.recommend))
          .requireValue
          .loadingMore,
      isTrue,
    );
    final m2 = notifier.loadMore();
    bGate.complete(items('B', 12));
    await Future.wait([m1, m2]);

    final after = container
        .read(homeFeedProvider(HomeTab.recommend))
        .requireValue;
    // 第一次追加 10 条 B，串行执行的第二次触底把源缓存剩余 2 条也吐出；
    // 关键约束是 b 只请求了一次、没有并发重复拉源。
    expect(after.items, hasLength(22));
    expect(after.items.where((f) => f.package == 'b.ts'), hasLength(12));
    expect(after.loadingMore, isFalse);
    expect(bCalls, 1);
  });

  testWidgets('首屏只展示 10 条，loadMore 后再追加 10 条', (tester) async {
    _tallViewport(tester);
    final a = (await tester.runAsync(() => _entry('a.ts')))!;
    final c = ProviderContainer(
      overrides: [
        pluginManagerProvider.overrideWith(
          () => _FakeManager(
            entries: [a],
            latest: (_) async => [
              for (var i = 1; i <= 25; i++)
                BangumiItem.fromJson({
                  'cover': '',
                  'title': 'T$i',
                  'url': 'u/$i',
                })!,
            ],
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: _app(
          [
            const SliverToBoxAdapter(child: HomeTabBar()),
            const HomeFeedSection(),
          ],
          [
            pluginManagerProvider.overrideWith(
              () => _FakeManager(entries: [a], latest: (_) async => const []),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('T10'), findsOneWidget);
    expect(find.text('T11'), findsNothing);

    await c.read(homeFeedProvider(HomeTab.recommend).notifier).loadMore();
    await tester.pumpAndSettle();
    expect(find.text('T20'), findsOneWidget);
    expect(find.text('T21'), findsNothing);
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
