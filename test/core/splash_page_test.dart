import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grain_video/core/widgets/splash_page.dart';

/// 启动页（Figma 320:14190）布局回归：文案齐全、无溢出、
/// 真实进度驱动加载条。
void main() {
  Future<void> pumpSplash(
    WidgetTester tester, {
    ValueNotifier<double>? progress,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // 版本号走 PackageInfo 平台通道：测试环境无实现时 FutureBuilder
    // 停在快照态（cachedVersion 空串），不影响布局断言。
    await tester.pumpWidget(SplashPage(progress: progress));
    await tester.pump();
  }

  testWidgets('390x844 设计稿尺寸：文案齐全且无溢出', (tester) async {
    await pumpSplash(tester);
    for (final text in [
      '生长即进度',
      '追剧 · 追番 · 追漫 · 一站式聚合',
      '多源聚合',
      '番剧 · 漫画 · 小说',
      '扩展生态',
      '社区插件即装即用',
      '离线下载',
      '缓存剧集随时观看',
      '正在为你准备片库…',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // 品牌名 + 底部版本行（测试环境无版本号时同显「禾禾影视」）。
    expect(find.text('禾禾影视'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面宽屏尺寸：等比缩放不溢出', (tester) async {
    await pumpSplash(tester, size: const Size(1080, 720));
    // 兜底循环进度条（progress 为空）运行中也不得有异常/溢出。
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('禾禾影视'), findsNWidgets(2));
  });

  testWidgets('真进度驱动加载条填充比例', (tester) async {
    final progress = ValueNotifier<double>(0.4);
    addTearDown(progress.dispose);
    await pumpSplash(tester, progress: progress);
    await tester.pump(const Duration(milliseconds: 400));

    FractionallySizedBox fill() => tester.widget<FractionallySizedBox>(
      find.descendant(
        of: find.byType(SplashPage),
        matching: find.byType(FractionallySizedBox),
      ),
    );
    expect(fill().widthFactor, closeTo(0.4, 0.01));

    progress.value = 1.0;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(fill().widthFactor, closeTo(1.0, 0.01));
  });
}
