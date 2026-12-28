import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:screen_brightness/screen_brightness.dart';

import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/services/player_av_session.dart';
import 'package:grain_video/core/services/system_volume.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/settings/app_settings.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_args.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';
import 'package:grain_video/features/player/widgets/gesture_hint_overlay.dart';
import 'package:grain_video/features/player/widgets/player_body_skeleton.dart';
import 'package:grain_video/features/player/widgets/player_error_view.dart';
import 'package:grain_video/features/player/widgets/player_portrait_body.dart';
import 'package:grain_video/features/player/widgets/player_video_area.dart';
import 'package:grain_video/features/player/widgets/tablet_split_body.dart';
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

  bool _orientationApplied = false;
  bool _lockPortrait = true;

  /// 本次会话曾出现过平板级窗口（短边 ≥600）：退出播放页时即使当前处于
  /// 分屏窄窗，也不把手机专用的 portraitUp 锁泄漏给整个平板。
  bool _everNonHandsetWindow = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final handset = Breakpoints.isHandset(size);
    _everNonHandsetWindow = _everNonHandsetWindow || !handset;
    if (!_orientationApplied) {
      _orientationApplied = true;
      _lockPortrait = handset;
      unawaited(
        _setOrientations(
          _lockPortrait
              ? const [DeviceOrientation.portraitUp]
              : const <DeviceOrientation>[],
        ),
      );
    } else if (!_immersive && _lockPortrait != handset) {
      // 分屏拖动窗口跨过 600dp 阈值时同步更新设备形态与方向锁。
      _lockPortrait = handset;
      unawaited(
        _setOrientations(
          _lockPortrait
              ? const [DeviceOrientation.portraitUp]
              : const <DeviceOrientation>[],
        ),
      );
    }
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

  /// 起播后开始 5s 周期落库；出错/未起播/暂停挂页时停写。
  void _syncProgressTimer(PlayerViewState state) {
    final active = state.isReady && state.started;
    if (active && _progressTimer == null) {
      _progressTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        // 暂停挂页不落库（显式落库由暂停/退出/切后台触发）。
        unawaited(controller.saveProgress(onlyWhilePlaying: true));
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
    final handset = Breakpoints.isHandset(MediaQuery.sizeOf(context));
    setState(() {
      _immersive = false;
      _virtualRotate = false;
      if (!_immersive) _lockPortrait = handset;
    });
    // 手机转回竖屏；平板解锁交还系统（不强制转竖屏）。
    await _restoreOrientations();
  }

  Future<void> _restoreOrientations() async {
    await _setOrientations(
      _lockPortrait && !_everNonHandsetWindow
          ? const [DeviceOrientation.portraitUp]
          : const <DeviceOrientation>[],
    );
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
      final topInset = math.max(
        MediaQuery.paddingOf(context).top,
        MediaQuery.viewPaddingOf(context).top,
      );
      // 平板横屏：竖屏加载壳的 16:9 视频高在横屏下会占满整屏，把下方骨架
      // 挤出屏幕只剩整块深底（看着像卡住）。改摆成与分栏页同几何的骨架，
      // 详情回来后原地替换成 TabletSplitBody，无布局跳变。
      if (!_lockPortrait &&
          MediaQuery.orientationOf(context) == Orientation.landscape) {
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: _darkOverlayStyle,
          child: Scaffold(
            backgroundColor: AppTokens.darkBg,
            body: Column(
              children: [
                Container(height: topInset, color: AppTokens.darkBg),
                const Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: ColoredBox(color: AppTokens.darkBg)),
                      ClipRRect(
                        borderRadius: BorderRadius.horizontal(
                          left: Radius.circular(24),
                        ),
                        child: SizedBox(
                          width: 420,
                          child: ColoredBox(
                            color: AppTokens.surface,
                            child: PlayerBodySkeleton(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }
      // 加载页与正式页同壳：同底色、视频区同高；竖屏顶部为浅色状态栏。
      // 用户决定（2026-12-03）：进页不显示海报，视频区保持深色等待首帧。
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
                          child: const PlayerBodySkeleton(),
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
      return PlayerErrorView(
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
    // 平板横屏非沉浸走 Figma 143:346 分栏页；全屏与分栏共用常驻壳，
    // 只改视频矩形与右栏 Offstage，不销毁正文和视频元素。
    if (!_lockPortrait && windowLandscape) {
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
              child: TabletSplitBody(
                immersive: _immersive,
                controlsVisible: _controlsVisible,
                onToggleControls: _toggleControls,
                onExitFullscreen: () => unawaited(_exitImmersive()),
                onFullscreen: () => unawaited(_enterImmersive(landscape: true)),
                onBack: () => unawaited(Navigator.of(context).maybePop()),
              ),
            ),
          ),
        ),
      );
    }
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
                onBack: _immersive
                    ? () => unawaited(_exitImmersive())
                    : () => Navigator.of(context).maybePop(),
                onFullscreen: _immersive
                    ? () => unawaited(_exitImmersive())
                    : null,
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
                                        child: const PlayerPortraitBody(),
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
                                      child: const PlayerPortraitBody(),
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
