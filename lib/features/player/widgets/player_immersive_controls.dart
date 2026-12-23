import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/utils/duration_format.dart';
import 'package:grain_video/features/player/widgets/player_seek_bar.dart';
import 'package:grain_video/features/player/widgets/player_ep_sheet.dart';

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
              // 与详情页同一条进度条（全宽、从左边开始）：时间文字放到
              // 进度条下方左右两端，不再把进度条夹在中间。
              PlayerSeekBar(
                dark: true,
                position: controller.displayPosition(position),
                duration: duration,
                buffer: player.state.buffer,
                onSeek: (d) => unawaited(controller.seekTo(d)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      formatDuration(controller.displayPosition(position)),
                      style: const TextStyle(fontSize: 11, color: Colors.white),
                    ),
                    Text(
                      formatDuration(duration),
                      style: const TextStyle(fontSize: 11, color: Colors.white),
                    ),
                  ],
                ),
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
