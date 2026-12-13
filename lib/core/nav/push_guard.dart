import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// 路由去重（K-21）：同一 location 在 [window] 内只 push 一次。
///
/// 卡片点击没有节流时，快速双击会在同一帧各触发一次 `context.push`，
/// 压入两层播放页（两份 mpv 核心/路由栈），返回一次还停在播放页。
/// 这里按「location + 时间窗」挡住第二次；不同卡片的 location 不同，
/// 互不影响。仅用于 push 的二级页——一级 tab 仍走 `context.go`（R2-06）。
///
/// 去重窗口内点击被丢弃时返回 false，调用方一般无视返回值。
bool pushOnce(
  BuildContext context,
  String location, {
  Duration window = const Duration(milliseconds: 500),
}) {
  final now = DateTime.now();
  final last = _last;
  if (last != null &&
      last.location == location &&
      now.difference(last.at) < window) {
    return false;
  }
  _last = _LastPush(location, now);
  // 无效路由（配置错误）会让 push 抛 NavigationException；不吞掉会变成
  // 未捕获异步异常冒到 zone，这里留痕即可。
  unawaited(
    context.push(location).catchError((Object e, StackTrace st) {
      assert(() {
        debugPrint('pushOnce failed: $location $e');
        return true;
      }());
      return null;
    }),
  );
  return true;
}

/// 仅供测试：重置去重窗口（进程级静态状态会让连续用例互相误挡）。
@visibleForTesting
void resetPushGuard() => _last = null;

class _LastPush {
  const _LastPush(this.location, this.at);

  final String location;
  final DateTime at;
}

_LastPush? _last;
