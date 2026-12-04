import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/tokens.dart';
import '../providers/player_providers.dart';
import 'player_controls.dart';
import 'player_ep_sheet.dart';

/// 全屏底部：进度条 + 「选集 · 倍速 · 比例 · 锁屏 · 退出全屏」控制条
/// （帧 21:21；画质/投屏无底层能力未做——ABI 单流、无 cast）。
/// [onExitFullscreen] 为空时不渲染退出按钮（兼容旧调用）。
class ImmersiveControls extends ConsumerWidget {
  const ImmersiveControls({super.key, this.onExitFullscreen});

  final VoidCallback? onExitFullscreen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final state = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);

    // 暂停时 position 不再 tick；缓冲层要继续更新（预取仍在进行），
    // 所以同时监听 buffer 流，否则拖进度条后缓冲条看起来「不变」。
    return StreamBuilder(
      stream: player.stream.position,
      builder: (context, _) => StreamBuilder(
        stream: player.stream.buffer,
        builder: (context, __) {
          final position = player.state.position;
          final duration = controller.displayDuration(player.state.duration);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ImmersiveSeekBar(
                position: controller.displayPosition(position),
                duration: duration,
                buffer: player.state.buffer,
              ),
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Expanded(
                      child: _BarAction(
                        icon: Icons.video_library_outlined,
                        label: FlutterI18n.translate(
                          context,
                          'player.episodes',
                        ),
                        onTap: () => showPlayerEpSheet(context),
                      ),
                    ),
                    Expanded(
                      child: _BarAction(
                        icon: Icons.speed,
                        label:
                            '${FlutterI18n.translate(context, 'player.speed')} '
                            '${state.rate.toStringAsFixed(state.rate.truncateToDouble() == state.rate ? 1 : 2)}x',
                        onTap: () => showPlayerSpeedSheet(context),
                      ),
                    ),
                    Expanded(
                      child: _BarAction(
                        icon: Icons.aspect_ratio,
                        label: FlutterI18n.translate(
                          context,
                          switch (state.fit) {
                            BoxFit.cover => 'player.fitCover',
                            BoxFit.fill => 'player.fitFill',
                            _ => 'player.fitContain',
                          },
                        ),
                        onTap: () => ref
                            .read(playerControllerProvider.notifier)
                            .cycleFit(),
                      ),
                    ),
                    Expanded(
                      child: _BarAction(
                        icon: Icons.lock_open,
                        label: FlutterI18n.translate(context, 'player.lock'),
                        onTap: () => ref
                            .read(playerControllerProvider.notifier)
                            .toggleLock(),
                      ),
                    ),
                    if (onExitFullscreen != null)
                      Expanded(
                        child: _BarAction(
                          icon: Icons.fullscreen_exit,
                          label: FlutterI18n.translate(
                            context,
                            'player.exitFullscreen',
                          ),
                          onTap: onExitFullscreen!,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 控制条单项：小图标 + 12 号白字，居中。
class _BarAction extends StatelessWidget {
  const _BarAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppTokens.radiusChip),
      onTap: onTap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 16, color: Colors.white),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 横屏进度条：轨道/缓冲层/已播 + 两侧时间（seek 即跳，无手柄）。
class _ImmersiveSeekBar extends ConsumerStatefulWidget {
  const _ImmersiveSeekBar({
    required this.position,
    required this.duration,
    required this.buffer,
  });

  final Duration position;
  final Duration duration;
  final Duration buffer;

  @override
  ConsumerState<_ImmersiveSeekBar> createState() => _ImmersiveSeekBarState();
}

class _ImmersiveSeekBarState extends ConsumerState<_ImmersiveSeekBar> {
  double? _dragFraction;

  void _preview(double fraction) {
    setState(() => _dragFraction = fraction.clamp(0.0, 1.0));
  }

  void _commit() {
    final fraction = _dragFraction;
    setState(() => _dragFraction = null);
    if (fraction == null) return;
    final target = Duration(
      milliseconds: (fraction * widget.duration.inMilliseconds).round(),
    );
    unawaited(ref.read(playerControllerProvider.notifier).seekTo(target));
  }

  @override
  Widget build(BuildContext context) {
    final duration = widget.duration;
    final base = duration.inMilliseconds > 0
        ? widget.position.inMilliseconds / duration.inMilliseconds
        : 0.0;
    final fraction = (_dragFraction ?? base).clamp(0.0, 1.0);
    // buffer 是缓存终点时间戳（绝对值），不是剩余时长。
    final bufferedBase = duration.inMilliseconds > 0
        ? widget.buffer.inMilliseconds / duration.inMilliseconds
        : 0.0;
    final bufferFraction = bufferedBase < fraction ? fraction : bufferedBase;
    final shown = _dragFraction != null
        ? Duration(milliseconds: (fraction * duration.inMilliseconds).round())
        : widget.position;

    return SizedBox(
      height: 32,
      child: Row(
        children: [
          Text(
            formatDuration(shown),
            style: const TextStyle(fontSize: 11, color: Colors.white),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: LayoutBuilder(
                builder: (context, trackConstraints) {
                  void preview(double dx) =>
                      _preview(dx / trackConstraints.maxWidth);
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) {
                      preview(d.localPosition.dx);
                      _commit();
                    },
                    onHorizontalDragStart: (d) => preview(d.localPosition.dx),
                    onHorizontalDragUpdate: (d) => preview(d.localPosition.dx),
                    onHorizontalDragEnd: (_) => _commit(),
                    onHorizontalDragCancel: () =>
                        setState(() => _dragFraction = null),
                    child: SizedBox(
                      height: 32,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          FractionallySizedBox(
                            widthFactor: bufferFraction.clamp(0.0, 1.0),
                            alignment: Alignment.centerLeft,
                            child: Container(
                              height: 4,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                          FractionallySizedBox(
                            widthFactor: fraction,
                            alignment: Alignment.centerLeft,
                            child: Container(
                              height: 4,
                              decoration: BoxDecoration(
                                color: AppTokens.defaultPalette.primarySoft,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          Text(
            formatDuration(duration),
            style: const TextStyle(fontSize: 11, color: Colors.white),
          ),
        ],
      ),
    );
  }
}
