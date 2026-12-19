import 'dart:ui' show clampDouble;

import 'package:flutter/services.dart' show PredictiveBackEvent;
import 'package:material_ui/material_ui.dart';

/// Android 预测性返回转场：边缘滑动时当前页跟手位移并以中心缩小、展开圆角，
/// 底层页暗色遮罩随滑动淡出；松手未过阈值回弹，过阈值收掉当前页。
///
/// 直接监听 [WidgetsBindingObserver] 的返回手势事件，避免不同 Flutter 版本下
/// 内置转场对手势进度与屏幕圆角读取不一致导致的效果缺失。
class AppPredictiveBackPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPredictiveBackPageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 300);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _AppPredictiveBackTransition(
      route: route,
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    );
  }
}

class _AppPredictiveBackTransition extends StatefulWidget {
  const _AppPredictiveBackTransition({
    required this.route,
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final PageRoute<dynamic> route;
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  State<_AppPredictiveBackTransition> createState() =>
      _AppPredictiveBackTransitionState();
}

class _AppPredictiveBackTransitionState
    extends State<_AppPredictiveBackTransition>
    with WidgetsBindingObserver {
  bool _gestureActive = false;

  bool get _enabled => widget.route.isCurrent && widget.route.popGestureEnabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_enabled) return false;
    setState(() => _gestureActive = true);
    widget.route.handleStartBackGesture(progress: 1 - backEvent.progress);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (!_gestureActive) return;
    widget.route.handleUpdateBackGestureProgress(
      progress: 1 - backEvent.progress,
    );
  }

  @override
  void handleCancelBackGesture() {
    if (!_gestureActive) return;
    setState(() => _gestureActive = false);
    widget.route.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    if (!_gestureActive) return;
    setState(() => _gestureActive = false);
    widget.route.handleCommitBackGesture();
  }

  @override
  Widget build(BuildContext context) {
    final routeAnim = widget.animation;
    final secondaryAnim = widget.secondaryAnimation;
    if (!_gestureActive && routeAnim.value >= 1.0) {
      return FadeForwardsPageTransitionsBuilder().buildTransitions(
        widget.route,
        context,
        routeAnim,
        secondaryAnim,
        _withScrim(widget.child, secondaryAnim),
      );
    }

    return AnimatedBuilder(
      animation: routeAnim,
      builder: (context, child) {
        final t = clampDouble(1.0 - routeAnim.value, 0.0, 1.0);
        final eased = Curves.easeOutCubic.transform(t);
        final scale = 1.0 - 0.08 * eased;
        final radius = 28.0 * eased;
        final dx = MediaQuery.widthOf(context) * 0.12 * eased;
        return Transform.translate(
          offset: Offset(dx, 0),
          child: Transform.scale(
            scale: scale,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: child,
            ),
          ),
        );
      },
      child: _withScrim(widget.child, secondaryAnim),
    );
  }

  Widget _withScrim(Widget child, Animation<double> secondaryAnim) {
    return AnimatedBuilder(
      animation: secondaryAnim,
      child: child,
      builder: (context, child) {
        final opacity = clampDouble(0.32 * secondaryAnim.value, 0.0, 1.0);
        if (opacity <= 0.001) return child!;
        return Stack(
          fit: StackFit.passthrough,
          children: [
            child!,
            Positioned.fill(
              child: ColoredBox(color: Colors.black.withValues(alpha: opacity)),
            ),
          ],
        );
      },
    );
  }
}
