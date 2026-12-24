import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/utils/duration_format.dart';
import 'package:grain_video/features/player/widgets/player_ep_sheet.dart';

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
        // 全屏入口按回调存在与否渲染：横屏分栏只给横屏全屏，不显示竖屏铺满。
        if (onPortraitFullscreen != null)
          IconButton(
            tooltip: FlutterI18n.translate(
              context,
              'player.portraitFullscreen',
            ),
            iconSize: 22,
            color: iconColor,
            padding: iconBtnPadding,
            constraints: iconBtnConstraints,
            icon: const Icon(Icons.stay_current_portrait),
            onPressed: onPortraitFullscreen,
          ),
        if (onLandscapeFullscreen != null)
          IconButton(
            tooltip: FlutterI18n.translate(
              context,
              'player.landscapeFullscreen',
            ),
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
