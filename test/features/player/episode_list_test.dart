import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/features/player/widgets/episode_list.dart';

void main() {
  test('选集分组边界：每组 20，末组按实际总数截断', () {
    expect(episodeGroupStart(-1, 252), 0);
    expect(episodeGroupStart(0, 252), 0);
    expect(episodeGroupStart(19, 252), 0);
    expect(episodeGroupStart(20, 252), 20);
    expect(episodeGroupStart(39, 252), 20);
    expect(episodeGroupStart(40, 252), 40);
    expect(episodeGroupStart(240, 252), 240);
    expect(episodeGroupStart(251, 252), 240);
    expect(episodeGroupStart(999, 252), 240);
    expect(episodeGroupStart(0, 0), 0);

    expect(episodeGroupEnd(0, 252), 20);
    expect(episodeGroupEnd(20, 252), 40);
    expect(episodeGroupEnd(240, 252), 252);
    expect(episodeGroupEnd(0, 17), 17);
  });

  testWidgets('长选集网格可懒加载定位当前集，点击回传下标', (tester) async {
    final controller = ScrollController();
    final currentCellKey = GlobalKey();
    addTearDown(controller.dispose);
    var tapped = -1;
    const current = 179;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            controller: controller,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverEpisodeGrid(
                  package: 'test',
                  titles: [for (var i = 0; i < 250; i++) ''],
                  urls: [for (var i = 0; i < 250; i++) 'ep-$i'],
                  currentIndex: current,
                  currentCellKey: currentCellKey,
                  progressOf: (_) => 0,
                  onTap: (i) => tapped = i,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    // 懒加载：跳转前当前格不应被提前构建。
    expect(find.byKey(currentCellKey), findsNothing);

    // 4 列网格：179 位于第 44 行（0 基），行高 + 间距 = SliverEpisodeGrid.rowStride。
    controller.jumpTo((179 ~/ 4) * SliverEpisodeGrid.rowStride);
    await tester.pump();
    final cellContext = currentCellKey.currentContext;
    expect(cellContext, isNotNull, reason: '跳到附近后当前格已被懒构建');

    Scrollable.ensureVisible(
      cellContext!,
      alignment: 0.35,
      duration: const Duration(milliseconds: 200),
    );
    await tester.pumpAndSettle();

    final cellRect = tester.getRect(find.byKey(currentCellKey));
    expect(cellRect.top, greaterThanOrEqualTo(0));
    expect(cellRect.bottom, lessThanOrEqualTo(600));

    await tester.tap(find.byKey(currentCellKey));
    expect(tapped, current);
  });

  test('集数标签：空标题回退两位集数，纯数字补零，长文案保留原文', () {
    expect(SliverEpisodeGrid.episodeLabel('', 0), '01');
    expect(SliverEpisodeGrid.episodeLabel('12', 11), '12');
    expect(SliverEpisodeGrid.episodeLabel('第3集', 2), '第3集');
    expect(
      SliverEpisodeGrid.episodeLabel('第20251018期 先导片上', 0),
      '第20251018期 先导片上',
    );
  });

  testWidgets('长集数文案保留原文并以两行小字号展示', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverEpisodeGrid(
                  package: 'test',
                  titles: const ['第20251018期 先导片上', '第20251019期 加更下'],
                  urls: const ['ep-1', 'ep-2'],
                  currentIndex: 0,
                  progressOf: (_) => 0,
                  onTap: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final text = tester.widget<Text>(find.text('第20251018期 先导片上'));
    expect(text.maxLines, 2);
    expect(text.style?.fontSize, 11);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(
      tester.getSize(find.text('第20251018期 先导片上')).height,
      greaterThan(20),
    );
    expect(
      tester.getSize(find.widgetWithText(InkWell, '第20251018期 先导片上')).height,
      48,
    );
  });
}
