import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:grain_video/core/widgets/splash/splash_feature_card.dart';
import 'package:grain_video/core/widgets/splash/splash_tablet_body.dart';
import 'package:grain_video/core/widgets/splash_page.dart';

void main() {
  Future<void> pumpSplash(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.localesTestValue = const [Locale('zh')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final progress = ValueNotifier<double>(0.5);
    addTearDown(progress.dispose);
    await tester.runAsync(() async {
      await tester.pumpWidget(SplashPage(progress: progress));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('iPad 竖屏 834×1194：独立画布尺寸、品牌胶囊、横排三卡与进度', (tester) async {
    await pumpSplash(tester, const Size(834, 1194));
    expect(find.byType(SplashTabletBody), findsOneWidget);
    expect(find.text('生长即进度'), findsOneWidget);
    expect(find.text('禾禾影视'), findsNWidgets(2));
    for (final t in ['多源聚合', '扩展生态', '离线下载']) {
      expect(find.text(t), findsOneWidget);
    }
    final cards = find.byType(SplashFeatureCard);
    expect(cards, findsNWidgets(3));
    final rects = [for (var i = 0; i < 3; i++) tester.getRect(cards.at(i))];
    expect(rects[0].left, closeTo(73, 0.5));
    expect(rects[1].left, closeTo(309, 0.5));
    expect(rects[2].left, closeTo(545, 0.5));
    expect(rects[0].top, closeTo(576, 0.5));
    expect(rects[0].width, closeTo(216, 0.5));
    expect(rects[0].height, closeTo(80, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('iPad 横屏 1194×834 与 1066×600：画布位置精确且矮窗口不溢出', (tester) async {
    await pumpSplash(tester, const Size(1194, 834));
    expect(find.byType(SplashTabletBody), findsOneWidget);
    final cards = find.byType(SplashFeatureCard);
    final rects = [for (var i = 0; i < 3; i++) tester.getRect(cards.at(i))];
    expect(rects[0].left, closeTo(271, 0.5));
    expect(rects[1].left, closeTo(495, 0.5));
    expect(rects[2].left, closeTo(719, 0.5));
    expect(rects[0].top, closeTo(478, 0.5));
    expect(rects[0].width, closeTo(204, 0.5));
    final halo = find.byWidgetPredicate(
      (w) =>
          w is CustomPaint &&
          w.painter != null &&
          w.painter.runtimeType.toString().contains('HaloRing'),
    );
    expect(halo, findsNWidgets(2));
    expect(tester.takeException(), isNull);

    await pumpSplash(tester, const Size(1066, 600));
    expect(find.byType(SplashTabletBody), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
