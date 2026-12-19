import 'dart:ui' show clampDouble, lerpDouble;

import 'package:flutter/services.dart' show PredictiveBackEvent, SwipeEdge;
import 'package:material_ui/material_ui.dart';

/// Android 预测性返回转场：当前页以卡片形式浮起（线性跟手缩放至 0.94、
/// 顺滑动方向轻移 4% 屏宽、展开 24dp 圆角与柔和投影），底层页由 0.97 同步
/// 归位至 1.0 并淡出暗色遮罩；松手后按 180ms 减速曲线从当前进度无缝收尾或回弹。
///
/// 直接监听 [WidgetsBindingObserver] 的返回手势事件，避免不同 Flutter 版本下
/// 内置转场对手势进度与屏幕圆角读取不一致导致的效果缺失。
class AppPredictiveBackPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPredictiveBackPageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 240);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 200);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return PredictiveBackTransition(
      route: route,
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    );
  }
}

/// 可复用的预测性返回转场包装器，供自定义 `Page`（如播放页）接入同一套手势转场。
///
/// [fadeOnPush] 为 true 时，非跟手场景保留 260ms 淡入，手势返回期间不插入透明度层，
/// 避免播放器表面重建或黑闪。
class PredictiveBackTransition extends StatefulWidget {
  const PredictiveBackTransition({
    super.key,
    required this.route,
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
    this.fadeOnPush = false,
  });

  final PageRoute<dynamic> route;
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;
  final bool fadeOnPush;

  @override
  State<PredictiveBackTransition> createState() =>
      _PredictiveBackTransitionState();
}

class _PredictiveBackTransitionState extends State<PredictiveBackTransition>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const _releaseDuration = Duration(milliseconds: 180);

  late final AnimationController _releaseController;
  late final CurvedAnimation _releaseCurve;
  late final CurvedAnimation _fadeCurve;

  bool _gestureActive = false;
  bool _backGestureInFlight = false;
  bool _releaseCommitted = false;
  double _releaseStartT = 0.0;
  double _swipeDirection = 1.0;

  bool get _enabled => widget.route.isCurrent && widget.route.popGestureEnabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _releaseController = AnimationController(
      vsync: this,
      duration: _releaseDuration,
    );
    _releaseCurve = CurvedAnimation(
      parent: _releaseController,
      curve: Curves.easeOutCubic,
    );
    _fadeCurve = CurvedAnimation(
      parent: widget.animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _releaseController.addStatusListener(_handleReleaseStatus);
  }

  void _handleReleaseStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_releaseCommitted && mounted) {
      setState(() => _backGestureInFlight = false);
    }
  }

  @override
  void dispose() {
    _fadeCurve.dispose();
    _releaseController.removeStatusListener(_handleReleaseStatus);
    _releaseCurve.dispose();
    _releaseController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_enabled) return false;
    _releaseController.stop();
    setState(() {
      _swipeDirection = backEvent.swipeEdge == SwipeEdge.right ? -1.0 : 1.0;
      _gestureActive = true;
      _backGestureInFlight = true;
    });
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
    _beginRelease(commit: false);
    widget.route.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    if (!_gestureActive) return;
    _beginRelease(commit: true);
    widget.route.handleCommitBackGesture();
  }

  void _beginRelease({required bool commit}) {
    // 松手帧从手指当前进度接管，避免直接切到路由曲线或突变透明度造成跳变。
    final currentT = clampDouble(1.0 - widget.animation.value, 0.0, 1.0);
    setState(() {
      _gestureActive = false;
      _releaseCommitted = commit;
      _releaseStartT = currentT;
    });
    _releaseController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final routeAnim = widget.animation;
    final secondaryAnim = widget.secondaryAnimation;
    final motionEnabled = !MediaQuery.disableAnimationsOf(context);
    final useCardMotion =
        motionEnabled &&
        (_backGestureInFlight || (!widget.fadeOnPush && routeAnim.value < 1.0));

    Widget content = widget.child;
    if (useCardMotion) {
      content = AnimatedBuilder(
        animation: Listenable.merge([routeAnim, _releaseCurve]),
        child: content,
        builder: (context, child) {
          final t = _gestureActive
              ? clampDouble(1.0 - routeAnim.value, 0.0, 1.0)
              : _backGestureInFlight
              ? lerpDouble(
                  _releaseStartT,
                  _releaseCommitted ? 1.0 : 0.0,
                  _releaseCurve.value,
                )!
              : clampDouble(1.0 - routeAnim.value, 0.0, 1.0);
          if (t <= 0.0) return child!;

          final width = MediaQuery.widthOf(context);
          final scale = 1.0 - 0.06 * t;
          final radius = 24.0 * t;
          final dx = _swipeDirection * width * 0.04 * t;
          final opacity = _backGestureInFlight
              ? 1.0
              : clampDouble(routeAnim.value * 2.0, 0.0, 1.0);

          Widget card = DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16 * t),
                  blurRadius: 28,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: child,
            ),
          );
          card = Transform.translate(
            offset: Offset(dx, 0),
            child: Transform.scale(scale: scale, child: card),
          );
          if (opacity < 1.0) {
            card = Opacity(opacity: opacity, child: card);
          }
          return card;
        },
      );
    } else if (widget.fadeOnPush) {
      content = FadeTransition(opacity: _fadeCurve, child: content);
    }

    return _buildUnderlyingLayer(context, secondaryAnim, child: content);
  }

  /// 底层页随覆盖程度做 0.97→1.0 景深缩放，并叠加轻微暗色遮罩。
  Widget _buildUnderlyingLayer(
    BuildContext context,
    Animation<double> secondaryAnim, {
    required Widget child,
  }) {
    final motionEnabled = !MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: secondaryAnim,
      child: child,
      builder: (context, child) {
        final covered = clampDouble(secondaryAnim.value, 0.0, 1.0);
        if (covered <= 0.001) return child!;

        final scrim = ColoredBox(
          color: Colors.black.withValues(alpha: 0.16 * covered),
        );
        if (!motionEnabled) {
          return Stack(
            fit: StackFit.passthrough,
            children: [
              child!,
              Positioned.fill(child: scrim),
            ],
          );
        }

        return Stack(
          fit: StackFit.passthrough,
          children: [
            Transform.scale(scale: 1.0 - 0.03 * covered, child: child),
            Positioned.fill(child: scrim),
          ],
        );
      },
    );
  }
}
