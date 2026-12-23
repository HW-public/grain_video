import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/widgets/player_ep_sheet.dart';

/// 进度时间格式化：h:mm:ss / m:ss。
String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '${d.inMinutes}:$s';
}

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

/// 控制行：播放/暂停、下一集、倍速、选集、画面比例、两种全屏。
///
/// [dark] 同 [PlayerSeekBar]。全屏入口拆成两个（用户 2026-12-04 拍板，
/// 不再按片源自动判断方向）：竖屏全屏 = 当前窗口铺满；横屏全屏 =
/// 请求系统横屏。
class PlayerCtrlRow extends ConsumerWidget {
  const PlayerCtrlRow({
    super.key,
    required this.playing,
    required this.dark,
    this.onPortraitFullscreen,
    this.onLandscapeFullscreen,
  });

  final bool playing;
  final bool dark;
  final VoidCallback? onPortraitFullscreen;
  final VoidCallback? onLandscapeFullscreen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(playerControllerProvider.notifier);
    final state = ref.watch(playerControllerProvider);
    final player = ref.watch(playerProvider);
    final iconColor = dark
        ? Colors.white
        : Theme.of(context).colorScheme.onSurface;
    final hasNext =
        state.currentEpIndex >= 0 &&
        state.currentEpIndex + 1 < state.episodes.length;

    // 不写死行高：系统字体放大时按钮 intrinsic 高度可能超 48，
    // 硬约束会触发 BOTTOM OVERFLOW（用户真机抓包）。
    // 布局（用户拍板 2026-11-26）：左组=播放/下一集/时间，右组=倍速/选集/全屏；
    // 时间用 Expanded 吃掉中间余量，把右组顶到行尾（兼作溢出缓冲）。
    // 按钮统一紧凑化（用户拍板：组内 icon 间距调小）。
    const iconBtnPadding = EdgeInsets.symmetric(horizontal: 4);
    const iconBtnConstraints = BoxConstraints(minWidth: 36, minHeight: 36);
    final textBtnStyle = TextButton.styleFrom(
      foregroundColor: iconColor,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      minimumSize: const Size(0, 36),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return Row(
      children: [
        // 播放/暂停图标必须由 playing 流驱动：暂停后 position 流不再
        // tick，按 position 重建会让图标停在暂停前的状态。
        StreamBuilder<bool>(
          stream: player.stream.playing,
          initialData: playing,
          builder: (context, snapshot) {
            final isPlaying = snapshot.data ?? playing;
            return IconButton(
              tooltip: isPlaying ? 'pause' : 'play',
              // 用户拍板 2026-12-01：控制层图标整体收敛（28→24）。
              iconSize: 24,
              color: iconColor,
              padding: iconBtnPadding,
              constraints: iconBtnConstraints,
              icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow),
              onPressed: controller.toggle,
            );
          },
        ),
        // ±10s 按钮已去（用户拍板 2026-11-26）：屏幕双击手势已覆盖。
        if (hasNext)
          // 下一集：纯图标（用户拍板 2026-11-26，不要文字）。
          IconButton(
            tooltip: FlutterI18n.translate(context, 'player.next'),
            iconSize: 22,
            color: iconColor,
            padding: iconBtnPadding,
            constraints: iconBtnConstraints,
            icon: const Icon(Icons.skip_next),
            onPressed: () => unawaited(controller.nextEpisode()),
          ),
        // 进度时间：当前/总长，跟在「下一集」后（左组末尾）。
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              '${formatDuration(controller.displayPosition(player.state.position))}/'
              '${formatDuration(controller.displayDuration(player.state.duration))}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: iconColor.withValues(alpha: 0.85),
              ),
            ),
          ),
        ),
        TextButton(
          style: textBtnStyle,
          onPressed: () => showPlayerSpeedSheet(context),
          child: Text(
            '${state.rate.toStringAsFixed(state.rate.truncateToDouble() == state.rate ? 1 : 2)}x',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          ),
        ),
        if (state.episodes.isNotEmpty)
          TextButton(
            style: textBtnStyle,
            onPressed: () => showPlayerEpSheet(context),
            child: Text(
              FlutterI18n.translate(context, 'player.episodes'),
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
            ),
          ),
        // 画面比例三态循环（适应/铺满/拉伸）。
        TextButton(
          style: textBtnStyle,
          onPressed: () =>
              ref.read(playerControllerProvider.notifier).cycleFit(),
          child: Text(
            FlutterI18n.translate(context, switch (state.fit) {
              BoxFit.cover => 'player.fitCover',
              BoxFit.fill => 'player.fitFill',
              _ => 'player.fitContain',
            }),
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          ),
        ),
        // 两个全屏入口：竖屏铺满 / 系统横屏，不再自动判断。
        IconButton(
          tooltip: FlutterI18n.translate(context, 'player.portraitFullscreen'),
          iconSize: 22,
          color: iconColor,
          padding: iconBtnPadding,
          constraints: iconBtnConstraints,
          icon: const Icon(Icons.stay_current_portrait),
          onPressed: onPortraitFullscreen,
        ),
        IconButton(
          tooltip: FlutterI18n.translate(context, 'player.landscapeFullscreen'),
          iconSize: 22,
          color: iconColor,
          padding: iconBtnPadding,
          constraints: iconBtnConstraints,
          icon: const Icon(Icons.stay_current_landscape),
          onPressed: onLandscapeFullscreen,
        ),
      ],
    );
  }
}
