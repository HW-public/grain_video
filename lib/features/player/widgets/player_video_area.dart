import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';
import 'package:grain_video/features/player/widgets/player_seek_bar.dart';
import 'package:grain_video/features/player/widgets/player_ctrl_row.dart';
import 'package:grain_video/features/player/widgets/player_ep_sheet.dart';
import 'package:grain_video/features/player/widgets/player_gestures.dart';
import 'package:grain_video/features/player/widgets/player_immersive_controls.dart';

/// 视频渲染区：media_kit Video（contain，darkBg 留黑）+ 点击显隐的遮罩。
///
/// [immersive]（横屏全屏）：顶部标题 + 中央播放键 + 左右 ±10s + 底部
/// 进度条与「源 · 选集 · 倍速 · 退出全屏」控制条（设计稿播放器暗夜风格）。
/// 非 immersive（竖屏）：仅顶部标题 + 右下全屏键（控制条在下方亮底 body）。
class PlayerVideoArea extends ConsumerWidget {
  const PlayerVideoArea({
    super.key,
    required this.title,
    this.immersive = false,
    this.onBack,
    this.onFullscreen,
    this.onPortraitFullscreen,
    this.onLandscapeFullscreen,
    this.controlsVisible = true,
    this.onToggleControls,
    this.bottomPadding = 0,
  });

  final String title;
  final bool immersive;
  final VoidCallback? onBack;

  /// 全屏态：退出全屏。
  final VoidCallback? onFullscreen;

  /// 竖屏态：全屏但保持当前（竖屏）窗口。
  final VoidCallback? onPortraitFullscreen;

  /// 竖屏态：全屏并请求系统横屏。
  final VoidCallback? onLandscapeFullscreen;

  final bool controlsVisible;
  final VoidCallback? onToggleControls;

  /// 非沉浸态底部控制遮罩额外抬升高度（平板分栏贴屏底时避让系统导航栏）。
  final double bottomPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(videoControllerProvider);
    final state = ref.watch(playerControllerProvider);
    final player = ref.watch(playerProvider);

    return ColoredBox(
      color: AppTokens.darkBg,
      // 手势层：单击显隐控制、双击暂停/播放（全区域一致）、水平拖进度、
      // 垂直拖亮度/音量。锁屏态（帧 21:21「锁屏」）整体关闭手势，只留解锁钮。
      child: state.locked
          ? _buildStack(context, ref, controller, state, player)
          : PlayerGestures(
              onToggleControls: () => onToggleControls?.call(),
              child: _buildStack(context, ref, controller, state, player),
            ),
    );
  }

  Widget _buildStack(
    BuildContext context,
    WidgetRef ref,
    VideoController controller,
    PlayerViewState state,
    dynamic player,
  ) {
    final currentLineName =
        state.currentLineIndex >= 0 &&
            state.currentLineIndex < state.playLines.length
        ? state.playLines[state.currentLineIndex].name
        : '';
    return Stack(
      fit: StackFit.expand,
      children: [
        // 不再用 AspectRatio 钉死渲染盒：fit 三态（适应/铺满/拉伸）
        // 需要余量才能生效（cover 才有东西可裁、fill 才有东西可拉伸）。
        SizedBox.expand(
          child: Video(controller: controller, fit: state.fit, controls: null),
        ),
        // 加载/换集期间：libmpv 在新流首帧到达前会继续显示上一条流的
        // 最后一帧。先盖一层底色，避免「切到下一集还看到上一集画面」；
        // seek 冻结帧叠在这层之上，重开 seek 的过渡不受影响。
        if (!state.started) const ColoredBox(color: AppTokens.darkBg),
        // seek 重开流时先盖住最后一帧，避免黑屏闪一下。
        ValueListenableBuilder<Uint8List?>(
          valueListenable: ref
              .read(playerControllerProvider.notifier)
              .seekFrame,
          builder: (context, frame, _) {
            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: frame == null
                  ? const SizedBox.shrink()
                  : Image.memory(
                      frame,
                      key: ValueKey(frame.hashCode),
                      fit: state.fit,
                      gaplessPlayback: true,
                    ),
            );
          },
        ),
        // 起播前：加载环（design spec 07 VideoArea 首帧前）。
        // 自动重试中优先给文字提示（用户能知道系统在重试，不是死转圈）。
        // 出错：内联错误面板（保留播放页布局，不整页切错误页）。
        if (state.hasError)
          _InlineErrorPanel(
            error: state.error!,
            hasLines: hasLineChoices(state),
          )
        else if (!state.started && !state.retrying)
          Center(
            child: SizedBox(
              width: 48,
              height: 48,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          )
        // 起播后缓冲/停滞：小加载环 + 提示，不遮控制层。
        else if (state.buffering || state.stalled || state.retrying)
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0x99000000),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    FlutterI18n.translate(
                      context,
                      state.stalled || state.retrying
                          ? 'player.networkUnstable'
                          : 'player.bufferingText',
                    ),
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        if (controlsVisible && !state.locked) ...[
          // 顶部遮罩：返回 + 标题（横屏带「源」副标）+ ⋯ 播放设置。
          // 竖屏同款遮罩式（用户拍板 2026-11-26：控制件全部叠视频上）。
          // 全屏时 SafeArea 会扣掉状态栏/挖孔高度（真机 45dp）：固定 72
          // 高会被挤到 26.8，标题两行溢出 12px。高度要加上 inset。
          Align(
            alignment: Alignment.topCenter,
            child: Container(
              height:
                  (immersive ? 72 : 64) +
                  (immersive ? MediaQuery.paddingOf(context).top : 0),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x99000000), Colors.transparent],
                ),
              ),
              // 全屏（真实横屏）时避让刘海/挖孔；竖屏外壳已单独让位，
              // 这里 top:immersive 避免重复加内边距。
              child: SafeArea(
                top: immersive,
                bottom: false,
                child: Row(
                  children: [
                    // 返回：竖屏（帧 21:18 左上 ‹）与横屏都显示。
                    if (onBack != null)
                      IconButton(
                        tooltip: 'back',
                        color: Colors.white,
                        iconSize: 20,
                        icon: const Icon(Icons.arrow_back),
                        onPressed: onBack,
                      ),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          if (immersive &&
                              (state.displaySource.isNotEmpty ||
                                  currentLineName.isNotEmpty))
                            Text(
                              [
                                state.displaySource,
                                if (currentLineName.isNotEmpty) currentLineName,
                              ].where((s) => s.isNotEmpty).join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white.withValues(alpha: 0.7),
                              ),
                            ),
                        ],
                      ),
                    ),
                    // ⋯ 播放设置（帧 21:18/21:21 右上角，竖横屏都有）。
                    IconButton(
                      tooltip: 'settings',
                      color: Colors.white,
                      iconSize: 20,
                      icon: const Icon(Icons.more_vert),
                      onPressed: () => showPlayerSpeedSheet(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (immersive &&
            controlsVisible &&
            !state.locked &&
            !state.hasError) ...[
          // 左右跳段圆钮（用户拍板 2026-12-01：前进/后退统一 10s；
          // 双击已统一为暂停/播放，不再用于跳段）。
          const Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.only(left: 30),
              child: _MidSkipButton(seconds: -10, label: '<< 10s'),
            ),
          ),
          const Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: EdgeInsets.only(right: 30),
              child: _MidSkipButton(seconds: 10, label: '10s >>'),
            ),
          ),
          // 三区手势提示（帧 21:21 底部灰字）。
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 96),
              child: Row(
                children: [
                  Expanded(
                    child: _GestureHint(
                      text: FlutterI18n.translate(context, 'player.hintLeft'),
                    ),
                  ),
                  Expanded(
                    child: _GestureHint(
                      text: FlutterI18n.translate(context, 'player.hintCenter'),
                    ),
                  ),
                  Expanded(
                    child: _GestureHint(
                      text: FlutterI18n.translate(context, 'player.hintRight'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        // 中央播放键：竖横屏统一——随控制层显隐（锁屏时隐藏）。
        StreamBuilder(
          stream: player.stream.playing,
          builder: (context, _) {
            final playing = player.state.playing;
            // 中央键只在暂停时出现（大播放键）；播放中不再盖一个暂停键，
            // 避免和控制条左下角的暂停/播放重复（主流做法）。
            final show =
                controlsVisible &&
                !state.locked &&
                !playing &&
                !state.ended &&
                !state.hasError;
            if (!show) return const SizedBox.shrink();
            return const Center(child: _CenterPlayButton());
          },
        ),
        // 播完：结束面板（重播 / 下一集）。
        if (state.ended && !state.locked && !state.hasError)
          Center(
            child: _EndedPanel(
              onReplay: () => unawaited(
                ref.read(playerControllerProvider.notifier).replay(),
              ),
              onNext:
                  state.currentEpIndex >= 0 &&
                      state.currentEpIndex + 1 < state.episodes.length
                  ? () => unawaited(
                      ref.read(playerControllerProvider.notifier).nextEpisode(),
                    )
                  : null,
            ),
          ),
        if (immersive && controlsVisible && !state.locked && !state.hasError)
          // 底部遮罩：进度条 + 控制条。
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Color(0xA6000000), Colors.transparent],
                ),
              ),
              // 与竖屏控制层同左右内边距：进度条从左边 12 开始。
              padding: const EdgeInsets.fromLTRB(12, 24, 4, 8),
              // 全屏态 onFullscreen 语义为「退出全屏」。
              // SafeArea 让进度条/按钮避开底部手势条与刘海横屏。
              child: SafeArea(
                top: false,
                child: ImmersiveControls(onExitFullscreen: onFullscreen),
              ),
            ),
          )
        else if (immersive && state.locked)
          // 锁屏态：仅右侧居中解锁钮（帧 21:21「锁屏」语义）。
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 24),
              child: IconButton.filledTonal(
                tooltip: 'unlock',
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.13),
                  minimumSize: const Size(44, 44),
                ),
                color: Colors.white,
                iconSize: 20,
                icon: const Icon(Icons.lock_outline),
                onPressed: () =>
                    ref.read(playerControllerProvider.notifier).toggleLock(),
              ),
            ),
          )
        else if (!immersive && controlsVisible && !state.hasError)
          // 竖屏：底部遮罩叠进度条 + 控制行（用户拍板 2026-11-26：
          // 与横屏同款叠视频上，不再放外部 body）。
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Color(0xA6000000), Colors.transparent],
                ),
              ),
              padding: EdgeInsets.fromLTRB(12, 20, 4, bottomPadding),
              child: _PortraitControls(
                onPortraitFullscreen: onPortraitFullscreen,
                onLandscapeFullscreen: onLandscapeFullscreen,
              ),
            ),
          ),
      ],
    );
  }
}

/// 竖屏底部控制层：进度条 + 播放控制行（dark 样式叠视频上）。
class _PortraitControls extends ConsumerWidget {
  const _PortraitControls({
    this.onPortraitFullscreen,
    this.onLandscapeFullscreen,
  });

  final VoidCallback? onPortraitFullscreen;
  final VoidCallback? onLandscapeFullscreen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    // 暂停时 position 不再 tick；缓冲层要继续更新（预取仍在进行），
    // 同时监听 buffer 流，避免拖进度条后缓冲条看起来「不变」。
    return StreamBuilder(
      stream: player.stream.position,
      builder: (context, _) => StreamBuilder(
        stream: player.stream.buffer,
        builder: (context, __) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlayerSeekBar(
                dark: true,
                position: controller.displayPosition(player.state.position),
                duration: controller.displayDuration(player.state.duration),
                buffer: player.state.buffer,
                onSeek: (d) => unawaited(controller.seekTo(d)),
              ),
              PlayerCtrlRow(
                dark: true,
                playing: player.state.playing,
                onPortraitFullscreen: onPortraitFullscreen,
                onLandscapeFullscreen: onLandscapeFullscreen,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 横屏左右侧的圆形跳段键（帧 21:21：圆钮 + 下方「<< 15s」文字标签）。
class _MidSkipButton extends ConsumerWidget {
  const _MidSkipButton({required this.seconds, required this.label});

  final int seconds;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filledTonal(
          style: IconButton.styleFrom(
            backgroundColor: Colors.white.withValues(alpha: 0.13),
            minimumSize: const Size(44, 44),
          ),
          color: Colors.white,
          iconSize: 18,
          icon: Icon(seconds < 0 ? Icons.fast_rewind : Icons.fast_forward),
          onPressed: () => unawaited(
            ref
                .read(playerControllerProvider.notifier)
                .skip(Duration(seconds: seconds)),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: Colors.white.withValues(alpha: 0.7),
          ),
        ),
      ],
    );
  }
}

/// 三区手势提示灰字（帧 21:21 底部：双击/长按说明）。
class _GestureHint extends StatelessWidget {
  const _GestureHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 11,
        height: 1.5,
        color: Colors.white.withValues(alpha: 0.55),
      ),
    );
  }
}

/// 中央大播放键（暂停时显示）：双击只算一次，避免两次 toggle 相互抵消。
class _CenterPlayButton extends StatefulWidget {
  const _CenterPlayButton();

  @override
  State<_CenterPlayButton> createState() => _CenterPlayButtonState();
}

class _CenterPlayButtonState extends State<_CenterPlayButton> {
  DateTime? _lastTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        final now = DateTime.now();
        final last = _lastTap;
        _lastTap = now;
        if (last != null &&
            now.difference(last) < const Duration(milliseconds: 400)) {
          return; // 双击的第二下忽略
        }
        ProviderScope.containerOf(
          context,
        ).read(playerControllerProvider.notifier).toggle();
      },
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.88),
          shape: BoxShape.circle,
          boxShadow: const [
            BoxShadow(blurRadius: 12, color: Color(0x33000000)),
          ],
        ),
        child: const Icon(Icons.play_arrow, size: 24, color: AppTokens.darkBg),
      ),
    );
  }
}

/// 播放结束面板：重播 / 下一集。
class _EndedPanel extends StatelessWidget {
  const _EndedPanel({required this.onReplay, this.onNext});

  final VoidCallback onReplay;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xe6000000),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            FlutterI18n.translate(context, 'player.playbackEnded'),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: onReplay,
                child: Text(FlutterI18n.translate(context, 'player.replay')),
              ),
              if (onNext != null)
                TextButton(
                  onPressed: onNext,
                  child: Text(FlutterI18n.translate(context, 'player.next')),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 视频区内联错误面板：取流失败/起播超时等不切走整页，直接在播放画面
///（竖屏视频区/平板分栏左栏/全屏）上提示并提供重试与换线路。
class _InlineErrorPanel extends ConsumerWidget {
  const _InlineErrorPanel({required this.error, this.hasLines = false});

  final Object error;

  /// 插件返回多条线路时提供「换个线路」（弹线路列表）；单线路不展示。
  final bool hasLines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xCC000000),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline,
                  size: 28,
                  color: Colors.white70,
                ),
                const SizedBox(height: 6),
                Text(
                  friendlyError(context, error),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  error.toString(),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10, color: Colors.white54),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        visualDensity: VisualDensity.compact,
                        backgroundColor: Colors.white.withValues(alpha: 0.16),
                        foregroundColor: Colors.white,
                      ),
                      // 就地重开当前流；只有取流阶段失败才回退完整 load。
                      onPressed: () => unawaited(
                        ref
                            .read(playerControllerProvider.notifier)
                            .retryPlayback(),
                      ),
                      child: Text(
                        FlutterI18n.translate(context, 'common.retry'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    if (hasLines) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          visualDensity: VisualDensity.compact,
                          foregroundColor: Colors.white70,
                        ),
                        // 当前线路不可用：弹出线路列表换一条线路。
                        onPressed: () => showPlayerLineSheet(context),
                        child: Text(
                          FlutterI18n.translate(
                            context,
                            'player.switchLineAlt',
                          ),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
