import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/widgets/bangumi_card.dart';
import 'package:grain_video/core/widgets/sliver_poster_grid.dart';

void main() {
  Widget buildApp({
    required int columns,
    required int sections,
    required ScrollController controller,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 768,
          height: 600,
          child: CustomScrollView(
            controller: controller,
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 168)),
              for (var s = 0; s < sections; s++)
                SliverMainAxisGroup(
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox(height: 48)),
                    SliverPosterGrid(
                      itemCount: 12,
                      coverUrlOf: (_) => '',
                      itemBuilder: (context, i, cardWidth) => BangumiCard(
                        coverUrl: '',
                        title: 'S$s-$i',
                        width: cardWidth,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('多分区向下拖动全程无回跳，向上回滚同样平滑', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      buildApp(columns: 5, sections: 4, controller: controller),
    );

    final gesture = await tester.startGesture(const Offset(400, 550));
    var prev = controller.offset;
    for (var step = 0; step < 60; step++) {
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      // 每步手指上移 20px，滚动偏移应稳定 +20（首步含触摸阈值可能少几像素）。
      final delta = controller.offset - prev;
      expect(delta, lessThanOrEqualTo(20.01), reason: 'step $step 出现向下跳变');
      if (step > 2) {
        expect(delta, greaterThanOrEqualTo(19.9), reason: 'step $step 出现回跳');
      }
      prev = controller.offset;
    }
    await gesture.up();
    await tester.pumpAndSettle();
    final furthest = controller.offset;

    final up = await tester.startGesture(const Offset(400, 200));
    prev = controller.offset;
    for (var step = 0; step < 60; step++) {
      await up.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      final delta = controller.offset - prev;
      expect(
        delta,
        greaterThanOrEqualTo(-20.01),
        reason: 'up step $step 出现向上跳变',
      );
      expect(delta, lessThanOrEqualTo(0.01), reason: 'up step $step 滚动未跟随手指');
      prev = controller.offset;
      if (controller.offset == 0) break;
    }
    await up.up();
    await tester.pumpAndSettle();
    expect(furthest, greaterThan(1000));
    expect(controller.offset, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('列数与卡宽按可用宽计算，12 卡总高等于最高列', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      buildApp(columns: 5, sections: 1, controller: controller),
    );

    // 768 - 32 = 736；736 / 180 = 4 列，卡宽 = (736 - 30) / 4 = 176.5。
    const columns = 4;
    const cardWidth = (736 - PosterGrid.gap * (columns - 1)) / columns;
    const rowStride =
        cardWidth / BangumiCard.fallbackCoverRatio + 6 + 18 + PosterGrid.gap;
    final sliverBox = tester.renderObject<RenderSliver>(
      find.byType(SliverPosterGrid),
    );
    // 12 卡 = 3 行 × 4 列，底部留 9px padding。
    final expectedHeight =
        rowStride * 2 +
        (cardWidth / BangumiCard.fallbackCoverRatio + 6 + 18) +
        9;
    expect(
      (sliverBox.geometry?.scrollExtent ?? 0) - expectedHeight,
      closeTo(0, 0.01),
    );
  });
}
