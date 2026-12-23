import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:screen_brightness/screen_brightness.dart';

import 'package:grain_video/core/services/player_av_session.dart';
import 'package:grain_video/core/services/system_volume.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/widgets/player_controls.dart';

/// 视频区手势层（用户拍板 2026-11-23）：包在视频 Stack 最外层。
///
/// - 单击：显隐控制层；
/// - 双击：全区域任意位置都是暂停/播放（2026-12-18 用户拍板：去掉全屏
///   三区不同的双击效果，统一为暂停/播放，且不闪图标）；
/// - 水平拖动：进度预览气泡（松手才 seek，拖动中不跳帧）；
/// - 垂直拖动：左半屏亮度、右半屏音量（media_kit 音量 0~100）。
///
/// 底部进度条自带手势（opaque 子节点优先），不与本层冲突。
class PlayerGestures extends ConsumerStatefulWidget {
  const PlayerGestures({
    super.key,
    required this.child,
    required this.onToggleControls,
  });

  final Widget child;
  final VoidCallback onToggleControls;

  @override
  ConsumerState<PlayerGestures> createState() => _PlayerGesturesState();
}

enum _VerticalMode { brightness, volume }

class _PlayerGesturesState extends ConsumerState<PlayerGestures> {
  /// 水平拖动进度预览。
  bool _seeking = false;
  Duration _seekTarget = Duration.zero;
  double _seekStartFraction = 0;
  double _seekStartX = 0;

  /// 垂直拖动（亮度/音量）。
  _VerticalMode? _verticalMode;
  double _verticalBase = 0;
  double _verticalValue = 0;

  /// 长按倍速（帧 142:140/21:21 手势规范）：按住不动按半区定速——
  /// 左半 0.5x 慢放 / 右半 2.0x 倍速，松手恢复原倍速。
  static const double _holdSpeedLeft = 0.5;
  static const double _holdSpeedRight = 2.0;
  bool _holdingSpeed = false;
  double _holdRate = _holdSpeedRight;
  double _savedRate = 1.0;

  PlayerController get _controller =>
      ref.read(playerControllerProvider.notifier);

  @override
  void dispose() {
    if (_holdingSpeed) {
      unawaited(_controller.setRate(_savedRate));
    }
    // 注意：亮度还原只在播放页退出路径做。这里不能 reset——锁屏会把
    // 手势层卸载，卸载即重置会让用户刚调的亮度当场跳回系统值。
    super.dispose();
  }

  // ---- 双击：任意位置暂停/播放 ----

  void _onDoubleTap() {
    _controller.toggle();
  }

  // ---- 长按倍速 ----

  void _onLongPressStart(LongPressStartDetails d) {
    if (_holdingSpeed) return;
    final width = context.size?.width ?? 0;
    _holdRate = d.localPosition.dx < width / 2
        ? _holdSpeedLeft
        : _holdSpeedRight;
    final state = ref.read(playerControllerProvider);
    _savedRate = state.rate;
    setState(() => _holdingSpeed = true);
    unawaited(_controller.setRate(_holdRate));
  }

  void _onLongPressEnd() {
    if (!_holdingSpeed) return;
    setState(() => _holdingSpeed = false);
    unawaited(_controller.setRate(_savedRate));
  }

  // ---- 水平拖动进度 ----

  void _onHorizontalDragStart(DragStartDetails d) {
    final player = ref.read(playerProvider);
    final duration = _controller.displayDuration(player.state.duration);
    if (duration <= Duration.zero) return;
    final position = _controller.displayPosition(player.state.position);
    _seekStartFraction = (position.inMilliseconds / duration.inMilliseconds)
        .clamp(0.0, 1.0);
    _seekStartX = d.localPosition.dx;
    _seekTarget = position;
    setState(() => _seeking = true);
  }

  void _onHorizontalDragUpdate(DragUpdateDetails d) {
    if (!_seeking) return;
    final player = ref.read(playerProvider);
    final duration = _controller.displayDuration(player.state.duration);
    final width = context.size?.width ?? 1;
    final fraction =
        (_seekStartFraction + (d.localPosition.dx - _seekStartX) / width).clamp(
          0.0,
          1.0,
        );
    setState(() {
      _seekTarget = Duration(
        milliseconds: (fraction * duration.inMilliseconds).round(),
      );
    });
  }

  void _endHorizontalDrag() {
    if (!_seeking) return;
    final target = _seekTarget;
    setState(() => _seeking = false);
    unawaited(_controller.seekTo(target));
  }

  // ---- 垂直拖动：亮度 / 音量 ----

  Future<void> _onVerticalDragStart(DragStartDetails d) async {
    final width = context.size?.width ?? 0;
    final isLeft = d.localPosition.dx < width / 2;
    if (isLeft) {
      _verticalMode = _VerticalMode.brightness;
      _verticalBase = await ScreenBrightness().application.catchError(
        (Object _) => 0.5,
      );
    } else {
      _verticalMode = _VerticalMode.volume;
      // 音量手势作用到系统媒体音量（用户要求）；无原生通道时退回播放器音量。
      final system = await SystemVolume.get();
      _verticalBase = system ?? ref.read(playerProvider).state.volume / 100;
    }
    _verticalBase = _verticalBase.clamp(0.0, 1.0);
    _verticalValue = _verticalBase;
    setState(() {});
  }

  Future<void> _onVerticalDragUpdate(DragUpdateDetails d) async {
    final mode = _verticalMode;
    if (mode == null) return;
    final next = (_verticalValue - d.delta.dy / 240).clamp(0.0, 1.0);
    setState(() => _verticalValue = next);
    if (mode == _VerticalMode.brightness) {
      PlayerAvSession.brightnessTouched = true;
      await ScreenBrightness()
          .setApplicationScreenBrightness(next)
          .catchError((Object _) {});
    } else {
      PlayerAvSession.volumeTouched = true;
      // 先走系统媒体音量；通道不可用时退回播放器内部音量（桌面/测试）。
      final ok = await SystemVolume.set(next);
      if (!ok) await ref.read(playerProvider).setVolume(next * 100);
    }
  }

  void _endVerticalDrag() {
    if (_verticalMode == null) return;
    setState(() => _verticalMode = null);
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onToggleControls,
      onDoubleTap: _onDoubleTap,
      onLongPressStart: _onLongPressStart,
      onLongPressEnd: (_) => _onLongPressEnd(),
      onLongPressCancel: _onLongPressEnd,
      onHorizontalDragStart: _onHorizontalDragStart,
      onHorizontalDragUpdate: _onHorizontalDragUpdate,
      onHorizontalDragEnd: (_) => _endHorizontalDrag(),
      onHorizontalDragCancel: _endHorizontalDrag,
      onVerticalDragStart: (d) => unawaited(_onVerticalDragStart(d)),
      onVerticalDragUpdate: (d) => unawaited(_onVerticalDragUpdate(d)),
      onVerticalDragEnd: (_) => _endVerticalDrag(),
      onVerticalDragCancel: _endVerticalDrag,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          // 长按倍速中指示。
          if (_holdingSpeed)
            IgnorePointer(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 56),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xB3000000),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _holdRate < 1
                              ? Icons.slow_motion_video
                              : Icons.fast_forward,
                          size: 14,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${_holdRate}x',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          // 进度预览气泡。
          if (_seeking)
            IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xB3000000),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${formatDuration(_seekTarget)} / '
                    '${formatDuration(_controller.displayDuration(player.state.duration))}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          // 亮度/音量指示。
          if (_verticalMode != null)
            IgnorePointer(
              child: Align(
                alignment: _verticalMode == _VerticalMode.brightness
                    ? Alignment.centerLeft
                    : Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 40),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xB3000000),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _verticalMode == _VerticalMode.brightness
                              ? Icons.wb_sunny_outlined
                              : Icons.volume_up_outlined,
                          color: Colors.white,
                          size: 20,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${(_verticalValue * 100).round()}%',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
