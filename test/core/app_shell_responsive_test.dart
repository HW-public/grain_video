import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/app.dart';
import 'package:grain_video/core/widgets/app_bottom_nav.dart';
import 'package:grain_video/core/widgets/app_floating_nav_rail.dart';
import 'package:grain_video/core/widgets/app_side_rail.dart';

/// 导航形态只由窗口宽度决定：手机/平板竖屏用底导，平板横屏/桌面用 Rail。
void main() {
  Finder labelLike(String zh, String en) => find.byWidgetPredicate(
    (w) => w is Text && (w.data == zh || w.data == en),
  );
  Finder homeLabel() => labelLike('首页', 'Home');
  Finder searchLabel() => labelLike('搜索', 'Search');
  Finder meLabel() => labelLike('我的', 'Me');
  Future<void> pumpAt(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ProviderScope(child: HeHeApp()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('手机宽度用底部导航、无 Rail', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    expect(find.byType(AppBottomNav), findsOneWidget);
    expect(find.byType(AppSideRail), findsNothing);
    expect(find.byType(AppFloatingNavRail), findsNothing);
  });

  testWidgets('平板竖屏 768 仍用底部导航（对齐 iPad首页-竖屏帧）', (tester) async {
    await pumpAt(tester, const Size(768, 1024));
    expect(find.byType(AppBottomNav), findsOneWidget);
    expect(find.byType(AppSideRail), findsNothing);
    expect(find.byType(AppFloatingNavRail), findsNothing);
  });

  testWidgets('平板横屏 1024 用左侧悬浮胶囊导航（对齐 iPad首页-横屏帧 428:232）', (tester) async {
    await pumpAt(tester, const Size(1024, 768));
    final capsule = find.byType(AppFloatingNavRail);
    expect(capsule, findsOneWidget);
    expect(find.byType(AppSideRail), findsNothing);
    expect(find.byType(AppBottomNav), findsNothing);
    expect(tester.getTopLeft(capsule).dx, 16);
    expect(tester.getSize(capsule), const Size(88, 368));
    // 胶囊只有品牌标 + 4 项（首页/搜索/扩展/我的），无品牌名与副标题。
    expect(labelLike('禾禾影视', 'Grain Video'), findsNothing);
    expect(labelLike('聚合播放', 'All-in-one player'), findsNothing);
    expect(homeLabel(), findsOneWidget);
    expect(searchLabel(), findsOneWidget);
    expect(meLabel(), findsOneWidget);
    expect(labelLike('扩展', 'Extensions'), findsOneWidget);
    expect(
      find.descendant(of: capsule, matching: find.byType(Text)),
      findsNWidgets(4),
      reason: '胶囊内只有首页/搜索/扩展/我的 4 项文字',
    );

    // 选中底托与当前分支槽位居中；切换时与竖屏底导同曲线：旧底托收缩淡出、新底托放大淡入。
    final indicator = find.byKey(const ValueKey('floating-nav-indicator'));
    final outgoing = find.byKey(
      const ValueKey('floating-nav-indicator-outgoing'),
    );
    final startCenter = tester.getCenter(indicator);
    expect(
      startCenter.dx,
      moreOrLessEquals(tester.getCenter(homeLabel()).dx, epsilon: 0.5),
    );
    await tester.tap(meLabel());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(outgoing, findsOneWidget);
    double scaleYOf(Finder target) => tester
        .widget<Transform>(
          find.descendant(of: target, matching: find.byType(Transform)).first,
        )
        .transform
        .storage[5];
    final incomingScaleY = scaleYOf(indicator);
    expect(scaleYOf(outgoing), lessThan(1.0));
    expect(incomingScaleY, greaterThan(0.0));
    expect(incomingScaleY, lessThan(1.0));
    await tester.pump(const Duration(milliseconds: 200));
    expect(outgoing, findsNothing);
    expect(
      tester.getCenter(indicator).dy,
      moreOrLessEquals(startCenter.dy + 204, epsilon: 0.5),
    );
    // 恢复回首页分支，避免后续用例落在「我的」页（页内本身有 Extensions 行）。
    await tester.tap(homeLabel());
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('竖屏底导不显示 Rail 快捷入口', (tester) async {
    await pumpAt(tester, const Size(768, 1024));
    expect(find.byType(AppBottomNav), findsOneWidget);
    expect(labelLike('扩展管理', 'Extensions'), findsNothing);
  });

  testWidgets('底导滑动底托随 tab 切换移动且与槽位居中', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    final indicator = find.byKey(const ValueKey('bottom-nav-indicator'));
    expect(indicator, findsOneWidget);

    for (final label in [homeLabel(), searchLabel(), meLabel(), homeLabel()]) {
      final navLabel = find.descendant(
        of: find.byType(AppBottomNav),
        matching: label,
      );
      await tester.tap(navLabel);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.getCenter(indicator).dx,
        moreOrLessEquals(tester.getCenter(navLabel).dx, epsilon: 0.5),
        reason: '底托应与槽位居中',
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('底导切换时旧底托收缩淡出、新底托放大淡入', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    final incoming = find.byKey(const ValueKey('bottom-nav-indicator'));
    final outgoing = find.byKey(
      const ValueKey('bottom-nav-indicator-outgoing'),
    );
    expect(outgoing, findsNothing);

    await tester.tap(
      find.descendant(of: find.byType(AppBottomNav), matching: meLabel()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(outgoing, findsOneWidget);
    expect(incoming, findsOneWidget);
    // 中途：旧底托 scaleX 收缩、新底托 scaleX 尚未长满。
    double scaleXOf(Finder pill) => tester
        .widget<Transform>(
          find.descendant(of: pill, matching: find.byType(Transform)),
        )
        .transform
        .storage[0];
    expect(scaleXOf(outgoing), lessThan(1.0));
    expect(scaleXOf(incoming), greaterThan(0.0));
    expect(scaleXOf(incoming), lessThan(1.0));
    expect(
      tester.getCenter(incoming).dx,
      greaterThan(tester.getCenter(outgoing).dx),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(outgoing, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面 1440 展开品牌信息的 Rail', (tester) async {
    await pumpAt(tester, const Size(1440, 900));
    expect(find.byType(AppSideRail), findsOneWidget);
    expect(find.byType(AppFloatingNavRail), findsNothing);
    expect(find.byType(AppBottomNav), findsNothing);
    expect(labelLike('禾禾影视', 'Grain Video'), findsOneWidget);
    expect(labelLike('聚合播放', 'All-in-one player'), findsOneWidget);
  });

  testWidgets('各宽度下首页网格都无溢出', (tester) async {
    for (final size in const [
      Size(320, 568), // 窄屏小屏
      Size(390, 844), // 手机
      Size(768, 1024), // 平板竖屏
      Size(834, 1194), // iPad 竖屏设计帧
      Size(1024, 768), // 平板横屏
      Size(1194, 834), // iPad 横屏设计帧
      Size(1200, 800), // 桌面阈值
      Size(1440, 900), // 桌面
    ]) {
      await pumpAt(tester, size);
      expect(tester.takeException(), isNull, reason: '$size 出现布局异常');
    }
  });

  testWidgets('平板竖屏底栏 480×72（对齐 428:143），手机 288×64', (tester) async {
    await pumpAt(tester, const Size(768, 1024));
    final tabletPill = tester.getSize(
      find
          .descendant(
            of: find.byType(AppBottomNav),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(tabletPill, const Size(480, 72));

    await pumpAt(tester, const Size(390, 844));
    final phonePill = tester.getSize(
      find
          .descendant(
            of: find.byType(AppBottomNav),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(phonePill, const Size(288, 64));
  });
}
