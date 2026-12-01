import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/exceptions/error_text.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/widgets/episode_list.dart';
import '../../../extension/models.dart';
import '../providers/bangumi_providers.dart';
import '../providers/player_providers.dart';
import '../widgets/bangumi_info.dart';
import '../widgets/gesture_hint_overlay.dart';
import '../widgets/player_video_area.dart';

/// 播放页：竖屏（视频区 + 标题/剧集信息 body）⇄ 横屏（全屏沉浸）。
///
/// 进入时按 queryParams 取流（ep/src/title/bangumi）；退出（返回）前落库
/// 并恢复方向与系统栏。取流失败显示错误态 + 重试。
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key, required this.args});

  final PlayerArgs args;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  bool _immersive = false;
  bool _controlsVisible = false;
  Timer? _progressTimer;

  /// 首次进播放页的手势浮层（D4）：true = 待展示。
  late bool _showGestureHint = !AppSettings.gestureHintShown;

  /// build() 期缓存 notifier，dispose 里禁用 ref（riverpod 3 规则）。
  PlayerController? _controller;

  PlayerController get controller {
    final c = _controller;
    if (c != null) return c;
    // riverpod 3.3 的 WidgetRef 读取 notifier 类型可空，实际 build 期必已初始化。
    return _controller = ref.read(playerControllerProvider.notifier)!;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(controller.load(widget.args));
      }
    });
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    // 退出播放页：先暂停单例 Player（否则返回后视频还在出声），再落库。
    _controller?.pauseOnExit();
    unawaited(_controller?.saveProgress());
    unawaited(_restoreOrientations());
    super.dispose();
  }

  /// 起播后开始 5s 周期落库；出错/未起播时停表。
  void _syncProgressTimer(PlayerViewState state) {
    final active = state.isReady && state.started;
    if (active && _progressTimer == null) {
      _progressTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        unawaited(controller.saveProgress());
      });
    } else if (!active && _progressTimer != null) {
      _progressTimer!.cancel();
      _progressTimer = null;
    }
  }

  /// 全屏（用户拍板 2026-12-01）：按视频源方向选全屏模式——
  /// 竖屏源（高 > 宽）保持竖屏全屏，其余进入横屏全屏。
  /// 视频尺寸取自播后 media_kit 的元数据；未知（0）时按横屏处理。
  Future<void> _enterImmersive() async {
    final portraitSource = ref.read(playerControllerProvider).isPortraitSource;
    setState(() {
      _immersive = true;
      _controlsVisible = true;
    });
    await _setOrientations(
      portraitSource
          ? const [DeviceOrientation.portraitUp]
          : const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ],
    );
    await SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.immersiveSticky,
    ).catchError((Object _) => SystemUiMode.manual);
  }

  Future<void> _exitImmersive() async {
    setState(() => _immersive = false);
    await _restoreOrientations();
  }

  Future<void> _restoreOrientations() async {
    await _setOrientations(const [DeviceOrientation.portraitUp]);
    await SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    ).catchError((Object _) => SystemUiMode.manual);
  }

  /// 测试环境下平台通道无响应，吞掉异常即可。
  Future<void> _setOrientations(List<DeviceOrientation> orientations) {
    return SystemChrome.setPreferredOrientations(
      orientations,
    ).catchError((Object _) => <void>[]);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(playerControllerProvider);
    _syncProgressTimer(state);

    if (state.loading) {
      return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: Center(
          child: SizedBox(
            width: 48,
            height: 48,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      );
    }
    if (state.hasError) return _PlayerErrorView(error: state.error!);

    final page = _immersive ? _buildFullscreen(state) : _buildPortrait(state);
    if (!_showGestureHint) return page;
    return Stack(
      children: [
        page,
        GestureHintOverlay(
          onDismiss: () {
            setState(() => _showGestureHint = false);
            unawaited(AppSettings.setGestureHintShown());
          },
        ),
      ],
    );
  }

  /// 竖屏：顶部 16:9 视频区（darkBg 留黑，点击浮现控制层）
  /// + 下方标题/剧集信息（亮底 body，圆角顶角）。
  Widget _buildPortrait(PlayerViewState state) {
    final args = state.args;
    final cs = Theme.of(context).colorScheme;
    final episodeTitle = ref
        .read(playerControllerProvider.notifier)
        .currentEpisodeTitle;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: AppTokens.coverRatioVideo,
            child: PlayerVideoArea(
              title: args.title,
              controlsVisible: _controlsVisible,
              onToggleControls: () =>
                  setState(() => _controlsVisible = !_controlsVisible),
              onFullscreen: _enterImmersive,
              // 竖屏顶栏返回（帧 21:18 左上 ‹）。
              onBack: () => Navigator.of(context).maybePop(),
            ),
          ),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
              ),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Theme.of(context).dividerColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          episodeTitle.isEmpty
                              ? args.title
                              : '${args.title} · $episodeTitle',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                      if (args.src.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: cs.primary.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(
                              AppTokens.radiusChip,
                            ),
                          ),
                          child: Text(
                            args.src,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: cs.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (state.episodes.isNotEmpty) ...[
                    const SizedBox(height: AppTokens.space1),
                    Text(
                      FlutterI18n.translate(
                        context,
                        'detail.totalEpisodes',
                        translationParams: {
                          'count': '${state.episodes.length}',
                        },
                      ),
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppTokens.space3),
                  // 用户拍板 2026-12-01：详情页并入播放页——视频下方直接承接
                  // 详情内容：收藏/追番 → 选集列表（行内下载）→ 简介。
                  // 控制条「选集」按钮仍可快速打开选集弹层。
                  BangumiActionBar(
                    bangumi: BangumiRef(src: args.src, url: args.bangumi),
                    detail: BangumiDetail(
                      title: args.title,
                      cover: state.cover,
                      description: state.description,
                      episodes: state.episodes,
                    ),
                  ),
                  const SizedBox(height: AppTokens.space4),
                  if (state.episodes.isNotEmpty) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          FlutterI18n.translate(context, 'detail.episodes'),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                          ),
                        ),
                        Text(
                          FlutterI18n.translate(
                            context,
                            'detail.episodeCount',
                            translationParams: {
                              'count': '${state.episodes.length}',
                            },
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: cs.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.space3),
                    EpisodeList(
                      titles: [for (final e in state.episodes) e.title],
                      urls: [for (final e in state.episodes) e.url],
                      currentIndex: state.currentEpIndex,
                      onTap: (i) => unawaited(
                        ref
                            .read(playerControllerProvider.notifier)
                            .switchEpisode(state.episodes[i].url),
                      ),
                      downloadParamsOf: (i) => {
                        'pkg': args.src,
                        'bangumi': args.bangumi,
                        'ep': state.episodes[i].url,
                        'title': args.title,
                        'cover': state.cover,
                        'eptitle': state.episodes[i].title,
                      },
                    ),
                    const SizedBox(height: AppTokens.space4),
                  ],
                  Text(
                    FlutterI18n.translate(context, 'player.synopsis'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: AppTokens.space2),
                  DescriptionBlock(text: state.description),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 全屏：黑底满屏视频 + 顶部/底部遮罩控制条，‹ 退出全屏。
  /// 横屏源进横屏全屏；竖屏源保持竖屏全屏（同一套沉浸控件）。
  Widget _buildFullscreen(PlayerViewState state) {
    return Scaffold(
      backgroundColor: AppTokens.darkBg,
      body: PopScope(
        // 全屏下返回键先退出全屏，再退页面。
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_exitImmersive());
        },
        child: PlayerVideoArea(
          title: state.args.title,
          immersive: true,
          controlsVisible: _controlsVisible,
          onToggleControls: () =>
              setState(() => _controlsVisible = !_controlsVisible),
          onBack: () => unawaited(_exitImmersive()),
          // 控制条「退出全屏」按钮（竖屏/横屏全屏通用）。
          onFullscreen: () => unawaited(_exitImmersive()),
        ),
      ),
    );
  }
}

/// 错误态：错误信息 + 重试（取流失败 GrainException 等）。
class _PlayerErrorView extends ConsumerWidget {
  const _PlayerErrorView({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 48,
                color: cs.onSurface.withValues(alpha: 0.65),
              ),
              const SizedBox(height: 12),
              // 错误文案分层（D5）：友好主文案 + 技术细节小字。
              Text(
                friendlyError(context, error),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                error.toString(),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: cs.onSurface.withValues(alpha: 0.45),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: () => unawaited(
                  ref
                      .read(playerControllerProvider.notifier)
                      .load(ref.read(playerControllerProvider).args),
                ),
                child: Text(FlutterI18n.translate(context, 'common.retry')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
