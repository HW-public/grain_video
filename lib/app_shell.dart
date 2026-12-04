import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import 'core/services/notification_service.dart';
import 'core/update/update_check.dart';
import 'core/widgets/app_bottom_nav.dart';
import 'core/widgets/app_tab_scope.dart';

/// 一级页面外壳：home / search / me 三个分支共用单个 Scaffold + 底部导航。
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
    return Scaffold(
      // 页面底交给主题 scaffoldBackgroundColor（亮=pageBg / 暗=darkBg）。
      // 边到边：内容避开状态栏，底部导航避开系统手势条。
      body: SafeArea(
        top: true,
        bottom: false,
        child: AppTabScope(
          index: widget.shell.currentIndex,
          child: widget.shell,
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: AppBottomNav(
          currentIndex: widget.shell.currentIndex,
          onSelect: (i) => widget.shell.goBranch(
            i,
            // 重点当前 tab：回到该分支首页。
            initialLocation: i == widget.shell.currentIndex,
          ),
        ),
      ),
    );
  }
}
