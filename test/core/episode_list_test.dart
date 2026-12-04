import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/widgets/episode_list.dart';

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

  testWidgets('长选集可按行高定位当前集，再 ensureVisible 精确对齐', (tester) async {
    final controller = ScrollController();
    final currentRowKey = GlobalKey();
    addTearDown(controller.dispose);
    var tapped = -1;
    const current = 180;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            controller: controller,
            slivers: [
              SliverEpisodeList(
                titles: [for (var i = 0; i < 250; i++) '第${i + 1}集'],
                urls: [for (var i = 0; i < 250; i++) 'ep-$i'],
                currentIndex: current,
                currentRowKey: currentRowKey,
                onTap: (i) => tapped = i,
                downloadParamsOf: (_) => const {'pkg': 'test', 'ep': 'ep'},
              ),
            ],
          ),
        ),
      ),
    );

    // 懒加载：跳转前当前行不应被提前构建。
    expect(find.byKey(currentRowKey), findsNothing);

    controller.jumpTo(current * 49.0);
    await tester.pump();
    final rowContext = currentRowKey.currentContext;
    expect(rowContext, isNotNull, reason: '跳到附近后当前行已被懒构建');

    // ensureVisible 的 Future 需要测试帧推进才能完成，不能直接 await。
    Scrollable.ensureVisible(
      rowContext!,
      alignment: 0.35,
      duration: const Duration(milliseconds: 200),
    );
    await tester.pumpAndSettle();

    final rowRect = tester.getRect(find.byKey(currentRowKey));
    expect(rowRect.top, greaterThanOrEqualTo(0));
    expect(rowRect.bottom, lessThanOrEqualTo(600));

    await tester.tap(find.byKey(currentRowKey));
    expect(tapped, current);
  });
}
