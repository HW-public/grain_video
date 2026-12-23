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
    // 默认测试 locale 为 en，启动页按设备语言取文案；这里固定中文断言。
    tester.platformDispatcher.localesTestValue = const [Locale('zh')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    // 版本号走 PackageInfo 平台通道：测试环境无实现时 FutureBuilder
    // 停在快照态（cachedVersion 空串），不影响布局断言。
    // i18n 资源经 rootBundle 异步读取，需在真实异步区完成加载。
    await tester.runAsync(() async {
      await tester.pumpWidget(SplashPage(progress: progress));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
  }

  testWidgets('390x844 设计稿尺寸：文案齐全且无溢出', (tester) async {
    await pumpSplash(tester);
    for (final text in [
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

  testWidgets('环境动效循环运行，无溢出且可持续 pump', (tester) async {
    await pumpSplash(tester);
    // 推进到时间线中段，自定义绘制（光斑/光环/圆点）不应抛异常。
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 9));
    expect(tester.takeException(), isNull);
    // 两层光环 CustomPaint（远半圈在图标之后、近半圈叠在图标之上）。
    final halo = find.byWidgetPredicate(
      (w) =>
          w is CustomPaint &&
          w.painter != null &&
          w.painter.runtimeType.toString().contains('HaloRing'),
    );
    expect(halo, findsNWidgets(2));
  });

  testWidgets('减弱动效时动画不启动', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // 传真实进度：排除兜底进度条自身循环动画的干扰。
    final progress = ValueNotifier<double>(0.5);
    addTearDown(progress.dispose);
    tester.platformDispatcher.localesTestValue = const [Locale('zh')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: SplashPage(progress: progress),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    // 资源异步加载完成后 Localizations 会再补一帧；排掉它再断言无动画帧。
    await tester.pump(const Duration(milliseconds: 10));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
