import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/widgets/sliver_poster_grid.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/home/providers/home_providers.dart';
import 'package:grain_video/features/home/widgets/latest_sections.dart';

Widget _app(List<Widget> sections, List<Override> overrides) {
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
      // 分区是 sliver（K-08），必须放进真正的 CustomScrollView 才成立。
      home: Scaffold(body: CustomScrollView(slivers: sections)),
    ),
  );
}

BangumiItem _item(String title) =>
    BangumiItem.fromJson({'cover': '', 'title': title, 'url': 'u/$title'})!;

/// 视口拉高到能容纳两个分区的整卡：sliver 只构建视口内的分区，
/// 断言第二个分区必须让它真的在屏内（否则测的是懒加载而非分区逻辑）。
void _tallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('每个源各出一个分区，标题带扩展名', (tester) async {
    _tallViewport(tester);
    await tester.pumpWidget(
      _app(
        const [
          SourceLatestSection(package: 'a.ts', name: 'A 源'),
          SourceLatestSection(package: 'b.ts', name: 'B 源'),
        ],
        [
          pluginLatestProvider(
            'a.ts',
          ).overrideWith((ref) async => [_item('A1')]),
          pluginLatestProvider(
            'b.ts',
          ).overrideWith((ref) async => [_item('B1')]),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // 两个源 → 两个分区、两个带源名的标题（不能只写「最近更新」）。
    expect(find.text('A 源 · 最近更新'), findsOneWidget);
    expect(find.text('B 源 · 最近更新'), findsOneWidget);
    expect(find.text('A1'), findsOneWidget);
    expect(find.text('B1'), findsOneWidget);
  });

  testWidgets('单源失败只影响自己的分区，不牵连同屏其它源', (tester) async {
    _tallViewport(tester);
    await tester.pumpWidget(
      _app(
        const [
          SourceLatestSection(package: 'ok.ts', name: 'OK'),
          SourceLatestSection(package: 'bad.ts', name: 'BAD'),
        ],
        [
          pluginLatestProvider(
            'ok.ts',
          ).overrideWith((ref) async => [_item('OK1')]),
          pluginLatestProvider(
            'bad.ts',
          ).overrideWith((ref) async => throw StateError('boom')),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // 成功的源照常渲染；失败源的分区标题仍在（错误态可重试）。
    expect(find.text('OK · 最近更新'), findsOneWidget);
    expect(find.text('OK1'), findsOneWidget);
    expect(find.text('BAD · 最近更新'), findsOneWidget);
  });

  testWidgets('空源整区隐藏，不留空标题', (tester) async {
    _tallViewport(tester);
    await tester.pumpWidget(
      _app(
        const [
          SourceLatestSection(package: 'ok.ts', name: 'OK'),
          SourceLatestSection(package: 'empty.ts', name: 'EMPTY'),
        ],
        [
          pluginLatestProvider(
            'ok.ts',
          ).overrideWith((ref) async => [_item('OK1')]),
          pluginLatestProvider('empty.ts').overrideWith((ref) async => []),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('OK · 最近更新'), findsOneWidget);
    expect(find.text('EMPTY · 最近更新'), findsNothing);
  });

  testWidgets('分区放进 CustomScrollView 后滚动不抛异常', (tester) async {
    await tester.pumpWidget(
      _app(
        const [SourceLatestSection(package: 'a.ts', name: 'A 源')],
        [
          pluginLatestProvider(
            'a.ts',
          ).overrideWith((ref) async => [_item('A1'), _item('A2')]),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('分区用懒构建瀑布流 sliver（K-08：不再 shrinkWrap 嵌套滚动）', (tester) async {
    await tester.pumpWidget(
      _app(
        const [SourceLatestSection(package: 'a.ts', name: 'A 源')],
        [
          pluginLatestProvider(
            'a.ts',
          ).overrideWith((ref) async => [_item('A1'), _item('A2')]),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // 分区使用原生 SliverGrid 驱动的瀑布流（修复 SliverMasonryGrid 回跳）。
    expect(find.byType(SliverPosterGrid), findsOneWidget);
    expect(find.byType(SliverGrid), findsOneWidget);
    expect(find.byType(MasonryGridView), findsNothing);
  });
}
