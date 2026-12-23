import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:grain_video/features/player/utils/duration_format.dart';

/// 播放页进度条：轨道 + 缓冲层 + 已播条，点击/拖拽即 seek（无手柄）。
///
/// [dark] 为暗夜（横屏遮罩）样式；浅色 body 传 false。
class PlayerSeekBar extends StatefulWidget {
  const PlayerSeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.buffer = Duration.zero,
    this.dark = false,
  });

  final Duration position;
  final Duration duration;

  /// 缓存终点时间戳（mpv `demuxer-cache-time` 的绝对值，不是剩余时长）。
  final Duration buffer;
  final ValueChanged<Duration> onSeek;
  final bool dark;

  @override
  State<PlayerSeekBar> createState() => _PlayerSeekBarState();
}

class _PlayerSeekBarState extends State<PlayerSeekBar> {
  double? _dragFraction;

  Color _trackColor(BuildContext context) =>
      widget.dark ? const Color(0x33FFFFFF) : Theme.of(context).dividerColor;
  Color _playedColor(BuildContext context) =>
      Theme.of(context).colorScheme.primary;
  Color _bufferColor(BuildContext context) => widget.dark
      ? Colors.white.withValues(alpha: 0.45)
      : Theme.of(context).colorScheme.primary.withValues(alpha: 0.22);

  /// 拖动中只更新预览，松手才真正 seek（主流播放器行为）：
  /// 既避免连续 seek 把 HLS demuxer 打乱，也减少无谓的缓冲重开。
  void _preview(double dx, double width) {
    setState(() => _dragFraction = (dx / width).clamp(0.0, 1.0));
  }

  void _commit() {
    final fraction = _dragFraction;
    setState(() => _dragFraction = null);
    if (fraction == null) return;
    final target = Duration(
      milliseconds: (fraction * widget.duration.inMilliseconds).round(),
    );
    widget.onSeek(target);
  }

  @override
  Widget build(BuildContext context) {
    final duration = widget.duration;
    final base = duration.inMilliseconds > 0
        ? widget.position.inMilliseconds / duration.inMilliseconds
        : 0.0;
    final fraction = (_dragFraction ?? base).clamp(0.0, 1.0);
    // mpv 的 demuxer-cache-time（media_kit state.buffer）是缓存终点的时间
    // 戳（绝对值），不是「剩余时长」，直接用即可。
    final bufferedBase = duration.inMilliseconds > 0
        ? widget.buffer.inMilliseconds / duration.inMilliseconds
        : 0.0;
    // 缓冲层至少覆盖当前播放位置，避免落后时出现视觉断裂。
    final bufferFraction = bufferedBase < fraction ? fraction : bufferedBase;

    return LayoutBuilder(
      builder: (context, constraints) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            _preview(d.localPosition.dx, constraints.maxWidth);
            _commit();
          },
          onHorizontalDragStart: (d) =>
              _preview(d.localPosition.dx, constraints.maxWidth),
          onHorizontalDragUpdate: (d) =>
              _preview(d.localPosition.dx, constraints.maxWidth),
          onHorizontalDragEnd: (_) => _commit(),
          onHorizontalDragCancel: () => setState(() => _dragFraction = null),
          child: SizedBox(
            // 28→20：进度条视觉上向控制行靠近一点（用户 2026-12-04 反馈），
            // 20 的高度仍可舒适点按/拖动。
            height: 20,
            child: Align(
              alignment: Alignment.center,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    width: constraints.maxWidth,
                    height: 4,
                    decoration: BoxDecoration(
                      color: _trackColor(context),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  // 缓冲层：已播后方显示较浅轨道，表示已缓存范围。
                  // 长片里缓冲区只占总时长 1–3%，按比例画会细到看不见：
                  // 有缓存时给 3px 最小可见宽度。
                  if (bufferedBase > 0)
                    Container(
                      key: const ValueKey('seekbar-buffer'),
                      width: math.min(
                        constraints.maxWidth,
                        math.max(
                          3.0,
                          bufferFraction.clamp(0.0, 1.0) * constraints.maxWidth,
                        ),
                      ),
                      height: 4,
                      decoration: BoxDecoration(
                        color: _bufferColor(context),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  FractionallySizedBox(
                    widthFactor: fraction,
                    child: Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: _playedColor(context),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  // 拖动中的目标时间气泡（主流做法）。
                  if (_dragFraction != null)
                    Positioned(
                      left: (fraction * constraints.maxWidth - 30).clamp(
                        0.0,
                        constraints.maxWidth - 60,
                      ),
                      top: -30,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xd9000000),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            formatDuration(
                              Duration(
                                milliseconds:
                                    (fraction * widget.duration.inMilliseconds)
                                        .round(),
                              ),
                            ),
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
