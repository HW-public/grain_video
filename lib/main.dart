import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import 'package:grain_video/app.dart';
import 'package:grain_video/core/constants/app_title.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/services/notification_service.dart';
import 'package:grain_video/core/services/proxy_service.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/core/widgets/splash_page.dart';
import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/features/downloads/providers/download_manager.dart';
import 'package:grain_video/features/home/providers/home_providers.dart';
import 'package:grain_video/core/constants/log_tags.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 全局兜底：框架异常与未捕获异步异常至少进入应用日志（「运行日志」可查）。
  // 返回 false 保留默认上报行为（release 下落 logcat），不吞掉。
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    AppLogger.e(LogTag.flutter, details.exceptionAsString(), details.exception);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    AppLogger.e(LogTag.async, '$error', error);
    return false;
  };
  // Android 15+（含 Android 17）强制边到边：页面铺满全屏，
  // 状态栏/导航栏透明，由各页安全区避让。
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  MediaKit.ensureInitialized();
  // 全局代理覆盖尽早安装（须在任何 HttpClient 创建之前）。
  ProxyService.install();
  // 日志系统：回读历史错误日志（重启后可查）。
  unawaited(AppLogger.init());
  // 落盘改为合并批次：切后台/即将退出前必须把待写批次冲出去，
  // 否则最后几条错误日志可能留在内存里随进程消失。
  WidgetsBinding.instance.addObserver(_LogFlushObserver());
  // 下载完成通知（Android；初始化失败静默）。
  unawaited(NotificationService.init());

  // 启动页先行（品牌露出），初始化完成后切换主应用；保底 900ms 防闪跳。
  final stopwatch = Stopwatch()..start();
  // 共享容器：splash 与主应用同一 ProviderScope，状态不丢。
  // Player 惰性创建（首次进播放页才建）：热重启不再销毁存活的 mpv 核心，
  // 规避 media_kit dispose 与 mpv 线程的竞态崩溃（上游 #1430）。
  final container = ProviderContainer();
  // 下载管理器提前建立：注册跨 feature 网关，「我的」入口卡可直接显示下载数。
  container.read(downloadManagerProvider);
  // 启动页真进度通道：预加载各阶段汇报，加载条按真实进度推进。
  final splashProgress = ValueNotifier<double>(0.1);
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: SplashPage(progress: splashProgress),
    ),
  );

  final isDesktop =
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
  if (isDesktop) {
    // 桌面端必须先亮窗再慢慢初始化——waitUntilReadyToShow 会等就绪才显示，
    // 那时早已切到主应用，启动页将不可见。
    // 平台通道可能无响应（K-05）：超时/失败不阻塞启动，后续调用静默失败。
    try {
      await windowManager.ensureInitialized().timeout(
        const Duration(seconds: 2),
      );
      unawaited(windowManager.show());
      unawaited(windowManager.focus());
    } on Object catch (e) {
      AppLogger.w(LogTag.startup, 'windowManager init failed', e);
    }
  }

  // 设置读取在 3s 兜底之外（K-05）：shared_preferences 平台通道无响应时
  // 启动页会永久钉死。超时/失败保持默认设置继续，代理按已读值或默认值。
  try {
    await AppSettings.load().timeout(const Duration(seconds: 3));
  } on Object catch (e) {
    AppLogger.w(
      LogTag.startup,
      'AppSettings.load timeout/failed, use defaults',
      e,
    );
  }
  splashProgress.value = 0.15;
  ProxyService.update(
    AppSettings.proxyEnabled ? AppSettings.proxyMode : 'direct',
    AppSettings.proxyHost,
    AppSettings.proxyPort,
  );

  // 启动页真加载（用户拍板 2026-11-26，主流 App 同款）：插件装载 +
  // 首页首屏数据预取（推荐首源最新列表 + hero 轮播的历史/追更），进首页即见内容；
  // 首页改为顺序逐源加载后只预取首源，不并发拉齐所有源。上限 3s，弱网不卡启动页。
  // 单项失败静默（首页自走错误态）。
  Future<void> quiet(Future<Object?> f) =>
      f.then((_) {}, onError: (Object _) {});
  final preload = Future.wait([
    quiet(
      container
          .read(pluginManagerProvider.notifier)
          .load()
          .then((_) {
            splashProgress.value = 0.5; // 插件装载完成
            final entries = container.read(pluginManagerProvider);
            if (entries.isEmpty) return Future<void>.value();
            return quiet(
              container.read(
                pluginLatestProvider(entries.first.info.package).future,
              ),
            );
          })
          .then((_) => splashProgress.value = 0.85), // 首屏数据到手
    ),
    quiet(container.read(recentWatchProvider.future)),
    quiet(container.read(followsProvider.future)),
    // 版本号预热：启动页/我的/关于三处共用，页面构建时零等待。
    quiet(AppUpdater.currentVersion()),
  ]);
  await Future.any([preload, Future<void>.delayed(const Duration(seconds: 3))]);
  // 补满 100% 并留一拍让满格可见，再切主应用。
  splashProgress.value = 1.0;
  await Future<void>.delayed(const Duration(milliseconds: 150));

  if (isDesktop) {
    // 窗口参数后台补齐，不阻塞启动页露出。
    final title = await localizedAppTitle();
    unawaited(
      windowManager
          .setSize(const Size(1080, 720))
          .then((_) => windowManager.setMinimumSize(const Size(1080, 720)))
          .then((_) => windowManager.center())
          .then((_) => windowManager.setTitle(title)),
    );
  }

  final elapsed = stopwatch.elapsedMilliseconds;
  if (elapsed < 900) {
    await Future<void>.delayed(Duration(milliseconds: 900 - elapsed));
  }
  runApp(
    UncontrolledProviderScope(
      container: container,
      // 首次启动先进引导页，完成引导后写标记，之后冷启动直达首页。
      child: HeHeApp(
        initialLocation: AppSettings.onboardingDone
            ? null
            : AppRoutes.onboarding,
      ),
    ),
  );
}

/// 进程进入后台/退出前冲掉日志待写批次（事件循环内的合并窗口）。
class _LogFlushObserver extends WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // inactive 先于 paused/hidden 到达，覆盖「切后台后被杀」的路径。
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(AppLogger.flush());
    }
  }
}
