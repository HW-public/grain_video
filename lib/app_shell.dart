import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/services/notification_service.dart';
import 'package:grain_video/core/update/update_check.dart';
import 'package:grain_video/core/widgets/app_bottom_nav.dart';
import 'package:grain_video/core/widgets/app_floating_nav_rail.dart';
import 'package:grain_video/core/widgets/app_side_rail.dart';
import 'package:grain_video/core/widgets/app_tab_scope.dart';

/// 一级页面外壳：home / search / me 三个分支共用单个 Scaffold。
///
/// 导航形态按窗口宽度切换：compact/medium（手机、平板竖屏）用悬浮底导；
/// 平板横屏（expanded 且宽 <1200）用设计稿 428:232 左侧悬浮胶囊导航；
/// 桌面级宽屏（>=1200）用展开 `AppSideRail`。纯宽度判断，随横竖屏切换。
///
/// 切换 tab 只换 body（导航栏保持不动），修复整页路由滑入动画导致的
/// 底导「跳动」；分支常驻树中，当前索引经 [AppTabScope] 下发。
class HeHeAppShell extends StatefulWidget {
  const HeHeAppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  State<HeHeAppShell> createState() => _HeHeAppShellState();
}

class _HeHeAppShellState extends State<HeHeAppShell> {
  var _updateChecked = false;

  @override
  void initState() {
    super.initState();
    // 进程 attach 后再声明一次边到边：main() 里的调用发生在平台视图就绪前，
    // 个别真机会丢失，窗口退回旧版布局（状态栏不覆盖内容，insets 为 0），
    // 播放页黑色状态栏条随之失效。
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.edgeToEdge,
      ).catchError((Object _) => SystemUiMode.edgeToEdge),
    );
    // 下载完成通知点击 → 当前路由栈压入本地播放页；冷启动暂存的通知
    // 在注册时补发。回调捕获 shell State，先查 mounted 再读 context。
    NotificationService.registerDownloadHandler((location) {
      // 冷启动补发可能发生在 initState，等首帧结束再操作 Navigator。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || location.isEmpty) return;
        GoRouter.of(context).push(location);
      });
    });
    // 启动后静默检查 App 更新（首帧渲染完再发请求，不拖启动）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_updateChecked || !mounted) return;
      _updateChecked = true;
      // 始终检查：勾选「不再自动检查」只静默普通更新，
      // 强制更新仍会提示（见 checkAppUpdate）。
      checkAppUpdate(context, silent: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final sizeClass = Breakpoints.of(context);
    // medium（平板竖屏）仍用底导：设计稿 iPad 竖屏帧就是底导，
    // 600~840 之间塞 Rail 会把内容区压到 520 以下，反而更挤。
    final useRail = sizeClass == WindowSizeClass.expanded;
    void select(int i) => widget.shell.goBranch(
      i,
      // 重点当前 tab：回到该分支首页。
      initialLocation: i == widget.shell.currentIndex,
    );

    final body = SafeArea(top: true, bottom: false, child: widget.shell);
    final isDesktopWidth =
        MediaQuery.sizeOf(context).width >= AppSideRail.brandTextMinWidth;

    if (useRail && !isDesktopWidth) {
      // iPad 横屏（Figma 428:232）：左侧悬浮胶囊浮在页面背景上，不画通高白栏；
      // 内容区从 x=120 起（胶囊 16+88 与右间距 16 之外）。
      return Scaffold(
        extendBody: true,
        body: Stack(
          children: [
            Positioned.fill(
              left: AppFloatingNavRail.reservedWidth,
              child: SafeArea(
                top: true,
                bottom: true,
                left: false,
                child: AppTabScope(
                  index: widget.shell.currentIndex,
                  child: widget.shell,
                ),
              ),
            ),
            Positioned(
              left: 16,
              top: 16 + MediaQuery.paddingOf(context).top,
              child: AppFloatingNavRail(
                currentIndex: widget.shell.currentIndex,
                onSelect: select,
                onExtensions: () =>
                    GoRouter.of(context).push(AppRoutes.extensions),
              ),
            ),
          ],
        ),
      );
    }

    if (useRail) {
      return Scaffold(
        // Rail 的白底要一直铺到窗口顶（边到边下状态栏是透明的），
        // 只让 Rail 内部内容避让状态栏；内容区自己再包一层 SafeArea。
        body: Row(
          children: [
            AppSideRail(
              currentIndex: widget.shell.currentIndex,
              onSelect: select,
              showBrandText: true,
              // 桌面级宽度把「我的」里的常用入口提到一级（2026-12-14）；
              // 平板横屏悬浮胶囊与竖屏底导走各自入口。
              shortcuts: [
                AppRailShortcut(
                  icon: Icons.extension_outlined,
                  label: FlutterI18n.translate(context, 'me.extensions'),
                  onTap: () => GoRouter.of(context).push(AppRoutes.extensions),
                ),
              ],
            ),
            Expanded(
              child: SafeArea(
                top: true,
                bottom: true,
                left: false,
                child: AppTabScope(
                  index: widget.shell.currentIndex,
                  child: widget.shell,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      // 悬浮胶囊底导：让页面内容延伸到导航条后面，不垫整条通栏底色。
      extendBody: true,
      body: body,
      bottomNavigationBar: SafeArea(
        top: false,
        child: AppBottomNav(
          currentIndex: widget.shell.currentIndex,
          onSelect: select,
        ),
      ),
    );
  }
}
