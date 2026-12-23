import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:screen_brightness/screen_brightness.dart';

import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/search_intent.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/services/player_av_session.dart';
import 'package:grain_video/core/services/system_volume.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/features/player/widgets/episode_list.dart';
import 'package:grain_video/core/widgets/skeleton_pulse.dart';
import 'package:grain_video/core/widgets/skeleton_box.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/providers/bangumi_providers.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_args.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';
import 'package:grain_video/features/player/widgets/description_block.dart';
import 'package:grain_video/features/player/widgets/bangumi_action_bar.dart';
import 'package:grain_video/features/player/widgets/gesture_hint_overlay.dart';
import 'package:grain_video/features/player/widgets/player_batch_download_sheet.dart';
import 'package:grain_video/features/player/widgets/player_video_area.dart';
import 'package:grain_video/core/constants/log_tags.dart';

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

class _PlayerPageState extends ConsumerState<PlayerPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// 全屏沉浸态系统栏：黑色 + 浅色图标。
  static const _darkOverlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.black,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Colors.black,
    systemNavigationBarIconBrightness: Brightness.light,
  );

  /// 竖屏播放页系统栏（Figma 320:13366）：浅底 + 深色图标。
  static const _lightOverlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarColor: AppTokens.playerPageBg,
    systemNavigationBarIconBrightness: Brightness.dark,
  );

  bool _immersive = false;

  /// 系统拒绝横屏时的兜底：内容虚拟旋转（此时布局走 [_fs] 的旋转路径）。
  bool _virtualRotate = false;

  /// 进页即显示控制层：否则首次进入只有裸画面（返回/播放/进度条都不可见），
  /// 手势提示浮层还会吞掉第一下点击。
  bool _controlsVisible = true;
  Timer? _progressTimer;

  /// 播放中控制层 3s 后自动隐藏（主流做法）；暂停/锁屏/错误时保持显示。
  Timer? _autoHideTimer;
  StreamSubscription<bool>? _playingSub;

  /// 全屏过渡动画（用户拍板 2026-12-01：虚拟旋转）：
  /// 0=竖屏小窗，1=全屏。横屏源在过渡中同步旋转 90°；
  /// 设备方向全程锁竖屏（内容旋转而非设备旋转），动画完全可控。
  /// 必须在 initState 创建（late 惰性初始化会在 dispose 时才创建
  /// Controller，触发「已卸载控件查祖先」断言）。
  late final AnimationController _fs;

  /// 首次进播放页的手势浮层（D4）：true = 待展示。
  late bool _showGestureHint = !AppSettings.gestureHintShown;

  /// build() 期缓存 notifier，dispose 里禁用 ref（riverpod 3 规则）。
  PlayerController? _controller;

  /// 进入播放页时的系统亮度/音量快照。用户要求：切后台、关闭、退出时
  /// 亮度和音量都恢复到这个初始值。音量同时保留播放器内部音量快照
  /// （桌面/无原生通道时手势走播放器音量）。
  double? _initialSystemBrightness;
  double? _initialSystemVolume;

  /// 延迟清掉窗口亮度覆盖的定时器（详见 [_scheduleBrightnessReset]）。
  Timer? _brightnessOverrideReset;

  /// 错误页出现时是否已安排退出全屏（避免每帧重复调度）。
  bool _errorExitScheduled = false;

  PlayerController get controller {
    final c = _controller;
    if (c != null) return c;
    // riverpod 3.3 的 WidgetRef 读取 notifier 类型可空，实际 build 期必已初始化。
    return _controller = ref.read(playerControllerProvider.notifier)!;
  }

  @override
  void initState() {
    super.initState();
    // 新一次进页：清掉上一位会话的音量/亮度手势标记。
    PlayerAvSession.reset();
    WidgetsBinding.instance.addObserver(this);
    _fs = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    // 虚拟旋转全屏：播放页全程锁竖屏，横屏全屏由内容旋转实现。
    unawaited(_setOrientations(const [DeviceOrientation.portraitUp]));
    // 播放页依赖边到边布局：内容铺到状态栏下，再用实体黑条占住
    // 状态栏高度（Android 15+ 忽略 statusBarColor）。真机上若窗口仍是
    // 旧版「状态栏不覆盖内容」布局，MediaQuery.padding.top 为 0，黑条
    // 画不出来；这里显式切回 edgeToEdge，保证布局与取高一致。
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.edgeToEdge,
      ).catchError((Object _) => SystemUiMode.edgeToEdge),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(controller.load(widget.args));
      // 播放状态驱动控制层自动显隐（暂停常显、播放 3s 后隐藏）。
      // 测试环境未初始化 MediaKit，playerProvider 会抛错，忽略即可。
      try {
        _playingSub ??= ref
            .read(playerProvider)
            .stream
            .playing
            .listen(_onPlayingChanged);
      } on Object {
        // 测试/无原生环境：不启用自动隐藏。
      }
      // 记录进入播放页时的系统亮度/音量，切后台/退出时恢复。独立异步，
      // 不阻塞起播（测试环境无平台通道时静默跳过）。
      unawaited(_captureInitialAvState());
    });
  }

  Future<void> _captureInitialAvState() async {
    try {
      _initialSystemBrightness = await ScreenBrightness().system;
    } on Object {
      // 系统亮度读不到时退回当前应用亮度（无覆盖时即系统亮度）。
      try {
        _initialSystemBrightness = await ScreenBrightness().application;
      } on Object {
        // 平台不支持：只做窗口级还原。
      }
    }
    final volume = await SystemVolume.get();
    if (mounted && volume != null) _initialSystemVolume = volume;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progressTimer?.cancel();
    _autoHideTimer?.cancel();
    unawaited(_playingSub?.cancel());
    _fs.dispose();
    // 退出播放页：先落库，再卸载媒体并停掉页面级定时器/mpv 日志订阅
    // （否则 mpv 在暂停态继续预读 HLS 分片，日志狂刷且失败无限重试）。
    // 这里不能动 provider state：dispose 处于树构建阶段，会触发
    // 「Tried to modify a provider while the widget tree was building」。
    // 锁屏态由下次 load() 的初始状态自动复位，无需 unlock。
    _controller?.pauseOnExit();
    unawaited(_controller?.saveProgress());
    _controller?.detachPage();
    unawaited(_restoreOrientations());
    // 退出播放页：音量与亮度恢复到进入时的初始值。
    unawaited(_restoreAvState());
    super.dispose();
  }

  /// 切后台暂停：Android 上 media_kit 不会自动停声，后台继续播放既费电
  /// 也容易被用户感知为「退出了还在放」。回到前台保持暂停，由用户手动继续。
  /// 同时把音量/亮度恢复进入播放页时的初始值（用户要求：切后台即恢复）。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // inactive 是切后台前最早的窗口失焦时机：在这里就暂停并还原音量/
    // 亮度（等 paused 再暂停会比其它播放器慢一拍，用户实测能听出来）。
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _controller?.pauseOnExit();
      unawaited(_controller?.saveProgress());
      // 亮度先写入窗口（该 ROM 会同步到系统亮度设置），暂不清覆盖；
      // 立即 reset 会把刚写入的系统亮度又还原掉（实测切后台失败）。
      unawaited(_restoreAvState(keepBrightnessOverride: true));
    }
    if (state == AppLifecycleState.resumed) {
      // 回前台：清掉窗口亮度覆盖，让窗口重新跟随系统亮度。
      unawaited(
        ScreenBrightness().resetApplicationScreenBrightness().catchError(
          (Object _) {},
        ),
      );
      // R2-09：后台期间起播看门狗会因 `_userPaused` 早退而失效，回前台
      // 若媒体还在但未起播（慢源），必须重建，否则永久转圈、无错误无重试。
      final controller = _controller;
      if (controller != null) {
        controller.rearmStartupWatch();
      }
    }
  }

  /// 恢复进入播放页时的音量与亮度。
  ///
  /// 亮度：个别 ROM 上窗口级亮度会同步到系统亮度设置，因此先按初始值
  /// 回写一次窗口亮度；切后台时保留窗口覆盖（立即 reset 会把系统亮度
  /// 又改回去），回前台/退页后再清掉覆盖。
  /// 音量：先恢复系统媒体音量（手势直接改的就是它），再恢复播放器
  /// 内部音量（无原生通道时的回退路径）。
  Future<void> _restoreAvState({bool keepBrightnessOverride = false}) async {
    // 只恢复本次会话用手势调过的项：用户若用硬件音量键/其它方式调整过，
    // 无条件写回初始值会覆盖这些调整。
    if (PlayerAvSession.brightnessTouched) {
      final brightness = _initialSystemBrightness;
      try {
        if (brightness != null) {
          await ScreenBrightness().setApplicationScreenBrightness(
            brightness.clamp(0.0, 1.0),
          );
          if (keepBrightnessOverride) {
            _brightnessOverrideReset?.cancel();
          } else {
            _scheduleBrightnessReset();
          }
        }
      } on Object {
        // 平台不支持或权限缺失：跳过。
      }
      PlayerAvSession.brightnessTouched = false;
    }
    if (PlayerAvSession.volumeTouched) {
      final systemVolume = _initialSystemVolume;
      if (systemVolume != null) {
        await SystemVolume.set(systemVolume);
      }
      _controller?.restoreInitialVolume();
      PlayerAvSession.volumeTouched = false;
    }
  }

  /// 延迟清掉窗口亮度覆盖：给系统同步亮度设置留一拍，避免立即 reset
  /// 把刚恢复的系统亮度又抵消（真机实测切后台不恢复的根因）。
  void _scheduleBrightnessReset() {
    _brightnessOverrideReset?.cancel();
    _brightnessOverrideReset = Timer(const Duration(milliseconds: 700), () {
      unawaited(
        ScreenBrightness().resetApplicationScreenBrightness().catchError(
          (Object _) {},
        ),
      );
    });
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

  /// 播放中 3s 无操作自动隐藏控制层（主流做法）；暂停/锁屏/错误时保持显示。
  void _scheduleAutoHide() {
    _autoHideTimer?.cancel();
    if (!mounted) return;
    final state = ref.read(playerControllerProvider);
    if (state.locked || state.hasError) return;
    final bool playing;
    try {
      playing = ref.read(playerProvider).state.playing;
    } on Object {
      return; // 测试/无原生环境。
    }
    if (!playing) return;
    _autoHideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      final current = ref.read(playerControllerProvider);
      if (current.locked || current.hasError) return;
      final bool stillPlaying;
      try {
        stillPlaying = ref.read(playerProvider).state.playing;
      } on Object {
        return;
      }
      if (!stillPlaying) return;
      if (_controlsVisible) setState(() => _controlsVisible = false);
    });
  }

  void _onPlayingChanged(bool playing) {
    if (!mounted) return;
    if (playing) {
      _scheduleAutoHide();
    } else {
      // 暂停：控制层常显，方便继续。
      _autoHideTimer?.cancel();
      if (!_controlsVisible) setState(() => _controlsVisible = true);
    }
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) {
      _scheduleAutoHide();
    } else {
      _autoHideTimer?.cancel();
    }
  }

  /// 进入全屏（用户 2026-12-04 拍板：两个入口，不再按片源判断方向）。
  /// - [landscape] = false：竖屏全屏——当前窗口直接铺满，不请求旋转；
  /// - [landscape] = true：横屏全屏——立即请求系统横屏；系统拒绝
  ///   （大屏/分屏）时用内容虚拟旋转兜底。
  Future<void> _enterImmersive({bool landscape = false}) async {
    AppLogger.i(LogTag.player, 'enterImmersive landscape=$landscape');
    setState(() {
      _immersive = true;
      _controlsVisible = true;
      _virtualRotate = false;
    });
    _scheduleAutoHide();
    await SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.immersiveSticky,
    ).catchError((Object _) => SystemUiMode.edgeToEdge);
    if (!landscape || !mounted || !_immersive) return;
    await _setOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    if (!mounted || !_immersive) return;
    Timer(const Duration(milliseconds: 700), () {
      if (!mounted || !_immersive) return;
      final size = MediaQuery.sizeOf(context);
      AppLogger.d(LogTag.player, 'fullscreen rotate check size=$size');
      if (size.width <= size.height) {
        setState(() => _virtualRotate = true);
        _fs.value = 1;
      }
    });
  }

  Future<void> _exitImmersive() async {
    final state = ref.read(playerControllerProvider);
    // 退出全屏必须解锁：竖屏没有解锁入口，锁状态会泄漏到竖屏页，
    // 导致手势层整个不挂载、控制层也隐藏。
    if (state.locked) {
      ref.read(playerControllerProvider.notifier).unlock();
    }
    _fs.value = 0;
    setState(() {
      _immersive = false;
      _virtualRotate = false;
    });
    // 横屏源：转回竖屏（系统旋转动画），竖屏源只恢复系统栏。
    await _restoreOrientations();
  }

  Future<void> _restoreOrientations() async {
    await _setOrientations(const [DeviceOrientation.portraitUp]);
    // 退出全屏后恢复全应用的边到边模式（首页 SafeArea / 播放页状态栏
    // 留白都以此为前提）；用 manual 会退回旧布局。
    await SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.edgeToEdge,
    ).catchError((Object _) => SystemUiMode.edgeToEdge);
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
    if (state.locked || state.hasError) {
      _autoHideTimer?.cancel();
    }

    // 换集时（loading 但已有选集）不切走整页：正文与选集列表保持，
    // 只有视频区回到海报态。仅首次进入（选集未就绪）显示加载页。
    if (state.loading && state.episodes.isEmpty) {
      // 加载页与正式页同壳：同底色、视频区同高；竖屏顶部为浅色状态栏。
      // 用户决定（2026-12-03）：进页不显示海报，视频区保持深色等待首帧。
      final topInset = math.max(
        MediaQuery.paddingOf(context).top,
        MediaQuery.viewPaddingOf(context).top,
      );
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: _lightOverlayStyle,
        child: Scaffold(
          backgroundColor: AppTokens.playerPageBg,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final bodyHeight = math.max(
                0.0,
                constraints.maxHeight - topInset,
              );
              final videoHeight =
                  (constraints.maxWidth / AppTokens.coverRatioVideo)
                      .clamp(0.0, bodyHeight)
                      .toDouble();
              return Column(
                children: [
                  Container(height: topInset, color: AppTokens.playerPageBg),
                  Expanded(
                    child: Stack(
                      children: [
                        // 视频区：集数加载阶段只留深色空面——加载状态由下方
                        // 骨架屏表达；视频区的加载环只在真正取流/等首帧时出现
                        // （正式页 PlayerVideoArea），两段 loading 不再重复。
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: videoHeight,
                          child: const ColoredBox(color: AppTokens.darkBg),
                        ),
                        // 正文骨架：与正式页同布局，数据就绪直接换成真内容，
                        // 不再是一大片空白等详情接口。
                        Positioned(
                          top: videoHeight,
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: const _PlayerBodySkeleton(),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
    }
    if (!state.hasError) {
      // 错误恢复后复位：否则第二次在（重新进入的）全屏里出错时不再
      // 自动退出横屏，用户会停在系统栏隐藏的横置错误页。
      _errorExitScheduled = false;
    }
    if (state.hasError) {
      // 全屏（尤其真实横屏）中出错：先退出沉浸/横屏，否则用户会停在
      // 一张横置、系统栏隐藏的错误页上。
      if (_immersive && !_errorExitScheduled) {
        _errorExitScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_exitImmersive());
        });
      }
      return _PlayerErrorView(
        error: state.error!,
        sourceTitle: state.args.title,
        onBack: () => Navigator.of(context).maybePop(),
      );
    }

    final page = _buildShell(state);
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

  /// 单壳布局（用户拍板 2026-12-01：虚拟旋转 + 可控过渡动画）：
  ///
  /// 视频层全程常驻同一元素（media_kit 输出面不重建，无黑闪），由
  /// [_fs] 驱动矩形与角度插值：竖屏源从「顶部 16:9」展开铺满；
  /// 横屏源按 (屏高 × 屏宽) 布局并同步旋转 90°——旋转后边界恰好铺满
  /// 竖屏窗口，设备本身全程锁定竖屏。正文层进全屏时 [Offstage] 保活
  /// （不销毁选集列表），且画在视频下层：退出动画期间视频收回时，
  /// 正文已就位，不会闪到视频上面。
  ///
  /// 手势/进度条无需改坐标：Flutter 拖拽识别在旋转后的局部坐标系里
  /// 判定方向（monodrag.dart 的 _getPrimaryValueFromOffset(movedLocally)），
  /// 用户把手机转过来后，视角内的左右滑即局部水平方向。
  Widget _buildShell(PlayerViewState state) {
    // 真实横屏全屏：横屏源 + 窗口已被系统转横时，整窗只放播放器。
    // 系统状态栏/导航/手势都按横屏窗口走（home 手势在横屏底部）；
    // 退出全屏的瞬间窗口还没转回竖屏，也走这里，避免用竖屏公式排横屏窗口。
    final windowLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    if (windowLandscape &&
        state.videoWidth > 0 &&
        state.videoHeight > 0 &&
        !state.isPortraitSource) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: _darkOverlayStyle,
        child: Scaffold(
          backgroundColor: AppTokens.darkBg,
          body: PopScope(
            canPop: !_immersive,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) unawaited(_exitImmersive());
            },
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => _scheduleAutoHide(),
              onPointerMove: (_) => _scheduleAutoHide(),
              child: PlayerVideoArea(
                title: state.args.title,
                immersive: true,
                controlsVisible: _controlsVisible,
                onToggleControls: _toggleControls,
                onBack: () => unawaited(_exitImmersive()),
                onFullscreen: () => unawaited(_exitImmersive()),
              ),
            ),
          ),
        ),
      );
    }
    final scaffoldBg = _immersive ? AppTokens.darkBg : AppTokens.playerPageBg;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // 竖屏按 Figma 320:13366 用浅色状态栏；全屏沉浸时隐藏系统栏。
      value: _immersive ? _darkOverlayStyle : _lightOverlayStyle,
      child: Scaffold(
        backgroundColor: scaffoldBg,
        body: PopScope(
          // 全屏下返回键先退出全屏，再退页面。
          canPop: !_immersive,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) unawaited(_exitImmersive());
          },
          child: Column(
            children: [
              if (_immersive)
                Container(
                  height: math.max(
                    MediaQuery.paddingOf(context).top,
                    MediaQuery.viewPaddingOf(context).top,
                  ),
                  color: Colors.black,
                )
              else
                SizedBox(
                  height: math.max(
                    MediaQuery.paddingOf(context).top,
                    MediaQuery.viewPaddingOf(context).top,
                  ),
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final screenW = constraints.maxWidth;
                    final screenH = constraints.maxHeight;
                    final baseHeight = (screenW / AppTokens.coverRatioVideo)
                        .clamp(0.0, screenH)
                        .toDouble();
                    // 竖屏源按真实比例加高视频区（9:16 不再只占屏宽 31%），
                    // 上限 62% 屏高给正文留空间；横屏源保持 16:9。
                    final sourceHeight =
                        state.isPortraitSource && state.videoWidth > 0
                        ? screenW * state.videoHeight / state.videoWidth
                        : baseHeight;
                    // 横屏窗口下 baseHeight(16:9) 可能超过屏高、高于 62%
                    // 上限；clamp 的下限必须不大于上限，否则直接抛错
                    // （真机横屏全屏触发过 ArgumentError）。
                    final upperPortrait = screenH * 0.62;
                    final portraitVideoHeight = sourceHeight
                        .clamp(
                          math.min(baseHeight, upperPortrait),
                          math.max(baseHeight, upperPortrait),
                        )
                        .toDouble();
                    // 元数据到达时高度平滑过渡，避免布局突然跳一下。
                    return TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: portraitVideoHeight),
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      builder: (context, animatedVideoHeight, _) =>
                          AnimatedBuilder(
                            animation: _fs,
                            builder: (context, _) {
                              final t = Curves.easeInOutCubic.transform(
                                _fs.value,
                              );
                              // 初始：顶部 16:9 横条；终态：竖屏源铺满 / 横屏源旋转铺满。
                              final portraitSource = state.isPortraitSource;
                              final targetW = portraitSource
                                  ? screenW
                                  : screenH;
                              final targetH = portraitSource
                                  ? screenH
                                  : screenW;
                              double lerp(double a, double b) =>
                                  a + (b - a) * t;
                              final w = lerp(screenW, targetW);
                              final h = lerp(animatedVideoHeight, targetH);
                              final angle = portraitSource
                                  ? 0.0
                                  : t * (math.pi / 2);
                              // 中心从「顶部横条的中线」移到屏幕中心。
                              final cx = screenW / 2;
                              final cy = lerp(
                                animatedVideoHeight / 2,
                                screenH / 2,
                              );
                              final video = Listener(
                                behavior: HitTestBehavior.translucent,
                                onPointerDown: (_) => _scheduleAutoHide(),
                                onPointerMove: (_) => _scheduleAutoHide(),
                                child: PlayerVideoArea(
                                  title: state.args.title,
                                  immersive: _immersive,
                                  controlsVisible: _controlsVisible,
                                  onToggleControls: _toggleControls,
                                  // 竖屏顶栏返回（帧 21:18 左上 ‹）；
                                  // 全屏顶栏返回退出全屏。
                                  onBack: _immersive
                                      ? () => unawaited(_exitImmersive())
                                      : () => Navigator.of(context).maybePop(),
                                  // 全屏控制条=退出全屏；竖屏两个入口：
                                  // 竖屏铺满 / 系统横屏。
                                  onFullscreen: _immersive
                                      ? () => unawaited(_exitImmersive())
                                      : null,
                                  onPortraitFullscreen: _immersive
                                      ? null
                                      : () => unawaited(_enterImmersive()),
                                  onLandscapeFullscreen: _immersive
                                      ? null
                                      : () => unawaited(
                                          _enterImmersive(landscape: true),
                                        ),
                                ),
                              );
                              // 全屏即时铺满（不再等元数据/播展开动画）；
                              // 只有系统拒绝横屏的虚拟旋转兜底才走旧插值布局。
                              if (_immersive && !_virtualRotate) {
                                return Stack(
                                  children: [
                                    // 正文保持挂载（不绘制），全屏往返时
                                    // 学习/滚动状态不重建。
                                    Positioned.fill(
                                      child: Offstage(
                                        offstage: true,
                                        child: const _PortraitBody(),
                                      ),
                                    ),
                                    Positioned.fill(child: video),
                                  ],
                                );
                              }
                              return Stack(
                                children: [
                                  Positioned(
                                    top: animatedVideoHeight,
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: Offstage(
                                      offstage: _immersive,
                                      child: const _PortraitBody(),
                                    ),
                                  ),
                                  Positioned(
                                    left: cx - w / 2,
                                    top: cy - h / 2,
                                    width: w,
                                    height: h,
                                    child: Transform.rotate(
                                      angle: angle,
                                      child: video,
                                    ),
                                  ),
                                  // 用户决定（2026-12-03）：播放页不显示海报，
                                  // 视频区首帧前保持深色 + 加载环。
                                ],
                              );
                            },
                          ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 竖屏正文层：标题/集数 + 收藏追番 + 选集列表（行内下载）+ 简介。
/// 独立于播放页壳：控制层显隐的 setState 不会重建它（避免 252 行
/// 选集列表跟着控制条闪烁/掉帧）。
class _PortraitBody extends ConsumerStatefulWidget {
  const _PortraitBody();

  @override
  ConsumerState<_PortraitBody> createState() => _PortraitBodyState();
}

class _PortraitBodyState extends ConsumerState<_PortraitBody> {
  final _scroll = ScrollController();
  final _currentRowKey = GlobalKey();
  String? _lastAligned;
  var _groupStart = 0;
  var _descending = false;

  /// 重建后的第一次对齐检查：PageStorage 恢复了滚动位置就跳过自动定位。
  var _didRestoreScrollCheck = false;

  /// 首次进入播放页不自动滚到当前集（用户 2026-12-04：一进来就被滚走，
  /// 顶部只剩标题与操作行）。之后切集（signature 变化）才跟随对齐。
  var _didInitialAlign = false;
  String? _showSig;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// 首次出选集/换集后自动定位当前集。4 列网格每行 48+10=58px，
  /// 先按行高跳到附近（只构建视口内格子），再 ensureVisible 精确对齐。
  void _scheduleCurrentAlignment(PlayerViewState state) {
    final index = state.currentEpIndex;
    if (index < 0 || state.episodes.isEmpty) return;
    final args = state.args;
    final signature = '${args.src}|${args.bangumi}|$index';
    if (_lastAligned == signature) return;
    if (!_didInitialAlign) {
      _didInitialAlign = true;
      _lastAligned = signature;
      return;
    }
    if (index < _groupStart || index >= _groupStart + episodeGroupSize) return;
    _lastAligned = signature;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _lastAligned != signature) return;
      if (!_scroll.hasClients) {
        _lastAligned = null; // 等下一次 build 重试
        return;
      }
      if (!_didRestoreScrollCheck) {
        _didRestoreScrollCheck = true;
        if (_scroll.position.pixels > 0) {
          return;
        }
      }
      final localIndex = index - _groupStart;
      final displayIndex = _descending
          ? episodeGroupEnd(_groupStart, state.episodes.length) -
                _groupStart -
                1 -
                localIndex
          : localIndex;
      final target = ((displayIndex ~/ 4) * SliverEpisodeGrid.rowStride)
          .clamp(0.0, _scroll.position.maxScrollExtent)
          .toDouble();
      _scroll.jumpTo(target);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _lastAligned != signature) return;
        final cellContext = _currentRowKey.currentContext;
        if (cellContext == null) return;
        Scrollable.ensureVisible(
          cellContext,
          alignment: 0.35,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        );
      });
    });
  }

  /// 吸顶选集头（Figma 320:13394~13403）：选集 + 全 N 集 + 倒序胶囊，
  /// 长剧集下方再排范围 chips。高度与 delegate 的 extent 精确一致（50/88）。
  Widget _episodeHeader(BuildContext context, PlayerViewState state) {
    final hasChips = state.episodes.length > episodeGroupSize;
    return Container(
      color: AppTokens.playerPageBg,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              children: [
                Text(
                  FlutterI18n.translate(context, 'detail.episodes'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppTokens.textPrimary,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  FlutterI18n.translate(
                    context,
                    'detail.totalEpisodes',
                    translationParams: {'count': '${state.episodes.length}'},
                  ),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTokens.textTertiary,
                  ),
                ),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(15),
                  onTap: () => setState(() => _descending = !_descending),
                  child: Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: AppTokens.surface,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: AppTokens.playerLine),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _descending
                              ? Icons.arrow_downward
                              : Icons.arrow_upward,
                          size: 13,
                          color: AppTokens.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          FlutterI18n.translate(
                            context,
                            _descending ? 'player.sortAsc' : 'player.sortDesc',
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppTokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (hasChips) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 28,
              child: _rangeChips(context, state.episodes.length),
            ),
          ],
        ],
      ),
    );
  }

  /// 长剧集范围 chips；点组只换显示范围并回到组首，不切播放、不重拉详情。
  Widget _rangeChips(BuildContext context, int totalCount) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var start = 0; start < totalCount; start += episodeGroupSize)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(15),
                onTap: () {
                  setState(() => _groupStart = start);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
                  });
                },
                child: Container(
                  constraints: const BoxConstraints(minWidth: 68),
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: start == _groupStart
                        ? AppTokens.playerMintSoft
                        : AppTokens.surface,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: start == _groupStart
                          ? AppTokens.mint.primary
                          : AppTokens.playerLine,
                    ),
                  ),
                  child: Text(
                    '${start + 1} - ${episodeGroupEnd(start, totalCount)}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: start == _groupStart
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: start == _groupStart
                          ? AppTokens.brandDeep
                          : AppTokens.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(playerControllerProvider);
    final args = state.args;
    final bangumi = BangumiRef(src: args.src, url: args.bangumi);
    final progressMap =
        ref.watch(episodeProgressProvider(bangumi)).value ??
        const <String, double>{};
    final episodeTitle = ref
        .read(playerControllerProvider.notifier)
        .currentEpisodeTitle;
    final currentIndex = state.currentEpIndex;
    final showSig = '${args.src}|${args.bangumi}';
    if (_showSig != showSig) {
      _showSig = showSig;
      _didInitialAlign = false;
      _lastAligned = null;
      _didRestoreScrollCheck = false;
    }
    final currentSignature = '$showSig|$currentIndex';
    if (currentIndex >= 0 && _lastAligned != currentSignature) {
      _groupStart = episodeGroupStart(currentIndex, state.episodes.length);
    }
    if (_groupStart >= state.episodes.length && state.episodes.isNotEmpty) {
      _groupStart = episodeGroupStart(
        state.episodes.length - 1,
        state.episodes.length,
      );
    }
    final visibleEnd = episodeGroupEnd(_groupStart, state.episodes.length);
    final groupEpisodes = state.episodes.sublist(_groupStart, visibleEnd);
    final orderedEpisodes = _descending
        ? groupEpisodes.reversed.toList()
        : groupEpisodes;
    _scheduleCurrentAlignment(state);

    final subtitle = currentIndex >= 0
        ? episodeTitle.isEmpty ||
                  RegExp(r'^(第\s*\d+\s*[集话]?|\d+)$').hasMatch(episodeTitle)
              ? '第 ${currentIndex + 1} 集 · ${args.src}'
              : '$episodeTitle · ${args.src}'
        : args.src;

    return ColoredBox(
      color: AppTokens.playerPageBg,
      child: CustomScrollView(
        key: const PageStorageKey('player-portrait-body'),
        controller: _scroll,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 13, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    args.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppTokens.textPrimary,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  BangumiActionBar(
                    bangumi: bangumi,
                    detail: BangumiDetail(
                      title: args.title,
                      cover: state.cover,
                      description: state.description,
                      episodes: state.episodes,
                    ),
                    currentEpisodeTitle: episodeTitle.isEmpty
                        ? '第 ${currentIndex + 1} 集'
                        : episodeTitle,
                    onBatchDownload: () =>
                        showPlayerBatchDownloadSheet(context),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Divider(height: 1, color: AppTokens.divider),
                  ),
                  Text(
                    FlutterI18n.translate(context, 'player.synopsis'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppTokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  DescriptionBlock(text: state.description),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Divider(height: 1, color: AppTokens.playerLine),
                  ),
                ],
              ),
            ),
          ),
          if (state.episodes.isEmpty && state.detailFailed)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => unawaited(
                      ref
                          .read(playerControllerProvider.notifier)
                          .retryLoadDetail(),
                    ),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text(
                      FlutterI18n.translate(
                        context,
                        'player.episodeLoadFailed',
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (state.episodes.isNotEmpty)
            SliverPersistentHeader(
              pinned: true,
              delegate: _StickyEpisodeHeaderDelegate(
                extent: state.episodes.length > episodeGroupSize ? 88 : 50,
                child: _episodeHeader(context, state),
              ),
            ),
          if (state.episodes.isNotEmpty) ...[
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverEpisodeGrid(
                package: args.src,
                titles: [for (final e in orderedEpisodes) e.title],
                urls: [for (final e in orderedEpisodes) e.url],
                currentIndex:
                    currentIndex >= _groupStart && currentIndex < visibleEnd
                    ? orderedEpisodes.indexWhere(
                        (e) => e.url == state.episodes[currentIndex].url,
                      )
                    : -1,
                currentCellKey: _currentRowKey,
                progressOf: (i) => progressMap[orderedEpisodes[i].url] ?? 0,
                onTap: (i) => unawaited(
                  ref
                      .read(playerControllerProvider.notifier)
                      .switchEpisode(orderedEpisodes[i].url),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 3,
                      decoration: BoxDecoration(
                        color: AppTokens.mint.primary,
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      FlutterI18n.translate(context, 'player.legendWatched'),
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Icon(
                      Icons.download_outlined,
                      size: 12,
                      color: AppTokens.textTertiary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      FlutterI18n.translate(context, 'player.legendDownloaded'),
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      FlutterI18n.translate(context, 'player.epGridHint'),
                      style: const TextStyle(
                        fontSize: 10,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 播放页正文骨架：与 [_PortraitBody] 首屏同构（标题/副标题/三列操作/
/// 简介/选集头/4 列网格/图例行），首次详情加载期间占位。
class _PlayerBodySkeleton extends StatelessWidget {
  const _PlayerBodySkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 24),
        children: [
          const SkeletonBox(width: 140, height: 24, radius: 4),
          const SizedBox(height: 4),
          const SkeletonBox(width: 110, height: 18, radius: 4),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < 3; i++)
                Expanded(
                  child: Column(
                    children: [
                      const SkeletonBox(width: 20, height: 20, radius: 4),
                      const SizedBox(height: 4),
                      SkeletonBox(width: 26, height: 15, radius: 4),
                    ],
                  ),
                ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, color: AppTokens.divider),
          ),
          const SkeletonBox(width: 36, height: 22, radius: 4),
          const SizedBox(height: 5),
          const SkeletonBox(height: 18, radius: 4),
          const SizedBox(height: 2),
          const SkeletonBox(height: 18, radius: 4),
          const SizedBox(height: 2),
          const Align(
            alignment: Alignment.centerLeft,
            child: SkeletonBox(width: 200, height: 18, radius: 4),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, color: AppTokens.playerLine),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const SkeletonBox(width: 36, height: 22, radius: 4),
              const SizedBox(width: 10),
              const SkeletonBox(width: 44, height: 17, radius: 4),
              const Spacer(),
              SkeletonBox(width: 72, height: 28, radius: 15),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                SkeletonBox(width: 68, height: 28, radius: 15),
              ],
            ],
          ),
          const SizedBox(height: 12),
          for (var row = 0; row < 3; row++) ...[
            Row(
              children: [
                for (var col = 0; col < 4; col++) ...[
                  if (col > 0)
                    const SizedBox(width: SliverEpisodeGrid.cellSpacing),
                  const Expanded(
                    child: SkeletonBox(
                      height: SliverEpisodeGrid.cellHeight,
                      radius: 10,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: SliverEpisodeGrid.cellSpacing),
          ],
          const SizedBox(height: 4),
          Row(
            children: [
              SkeletonBox(width: 10, height: 3, radius: 1.5),
              const SizedBox(width: 4),
              SkeletonBox(width: 44, height: 16, radius: 4),
              const SizedBox(width: 14),
              SkeletonBox(width: 12, height: 12, radius: 6),
              const SizedBox(width: 4),
              SkeletonBox(width: 44, height: 16, radius: 4),
              const Spacer(),
              SkeletonBox(width: 72, height: 14, radius: 4),
            ],
          ),
        ],
      ),
    );
  }
}

/// 错误态：错误信息 + 重试（取流失败 GrainException 等）。
class _PlayerErrorView extends ConsumerWidget {
  const _PlayerErrorView({
    required this.error,
    this.sourceTitle = '',
    this.onBack,
  });

  final Object error;

  /// 当前条目标题：出错页提供「换个源」（到搜索页用标题重新搜）。
  final String sourceTitle;

  /// 返回入口：错误页可能出现在全屏/横屏中，系统栏不可见时必须能退出。
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        children: [
          if (onBack != null)
            SafeArea(
              child: Align(
                alignment: Alignment.topLeft,
                child: IconButton(
                  tooltip: 'back',
                  icon: const Icon(Icons.arrow_back),
                  color: cs.onSurface,
                  onPressed: onBack,
                ),
              ),
            ),
          Center(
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
                    // 就地重开当前流；只有取流阶段失败才回退完整 load。
                    onPressed: () => unawaited(
                      ref
                          .read(playerControllerProvider.notifier)
                          .retryPlayback(),
                    ),
                    child: Text(FlutterI18n.translate(context, 'common.retry')),
                  ),
                  if (sourceTitle.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    TextButton(
                      // 源本身不可用时，到搜索页用标题重新聚合搜索换源。
                      onPressed: () {
                        SearchIntent.instance.request(sourceTitle);
                        context.go(AppRoutes.search);
                      },
                      child: Text(
                        FlutterI18n.translate(context, 'player.switchSource'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 吸顶选集头 delegate：min/max 固定且 build 返回等高 SizedBox，
/// 避免 pinned header 的 layoutExtent 断言（曾用可变高度白屏）。
class _StickyEpisodeHeaderDelegate extends SliverPersistentHeaderDelegate {
  _StickyEpisodeHeaderDelegate({required this.extent, required this.child});

  final double extent;
  final Widget child;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ClipRect(
      child: SizedBox(height: extent, child: child),
    );
  }

  @override
  bool shouldRebuild(covariant _StickyEpisodeHeaderDelegate oldDelegate) =>
      oldDelegate.extent != extent || oldDelegate.child != child;
}
