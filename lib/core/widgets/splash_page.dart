import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/splash/splash_backdrop_painter.dart';
import 'package:grain_video/core/widgets/splash/splash_body.dart';
import 'package:grain_video/core/widgets/splash/splash_tablet_body.dart';
import 'package:grain_video/core/widgets/splash/splash_metrics.dart';

/// 启动页（Figma 320:14190，390×844 薄荷绿稿）：
/// 薄荷底 + 双光斑 + 光环环线 + 品牌胶囊/图标/名/标语 + 三张特性卡 +
/// 真实进度条与版本号。初始化完成后由 main 切换到 HeHeApp。
///
/// 环境动效：`blob-tr` / `blob-bl` 缓慢漂移呼吸，`halo-ring` 多条天体轨道
/// 环绕中心运行（环心公转 + 椭圆轨道进动 + 行星绕行 + 呼吸/高光弧/脉冲圈，
/// 见 `HaloRingPainter`）。系统开启「减弱动效」时停在静态首帧。
class SplashPage extends StatefulWidget {
  const SplashPage({super.key, this.progress});

  /// 真实预加载进度（0~1，main 分阶段汇报）；null 走循环假进度兜底。
  final ValueNotifier<double>? progress;

  /// 设计稿基准尺寸（Figma 320:14190）。
  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with TickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 36),
  );

  /// 用户拖动产生的偏移（设计坐标归一化到 -1..1），松手后回弹到零。
  final ValueNotifier<Offset> _drag = ValueNotifier(Offset.zero);
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  );
  Offset _settleFrom = Offset.zero;
  Offset _dragStart = Offset.zero;
  bool _dragging = false;

  /// 轻点图标时的波纹/高光进度（0→1）。
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );

  /// 图标按下收缩（0→1，松手后反向恢复）。
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 110),
  );

  /// 轻点图标时的弹性回弹（行星/天体系统「弹一下」，幅度很小）。
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );

  /// 背景光斑点击弹跳：0=blob-tr，1=blob-bl，-1=无。
  late final AnimationController _blobBounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  final ValueNotifier<int> _blobIndex = ValueNotifier<int>(-1);

  /// 直接按住光斑拖动时的位移（设计稿像素），松手弹性归位。
  final ValueNotifier<Offset> _blobDrag = ValueNotifier(Offset.zero);
  late final AnimationController _blobSettle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );
  Offset _blobSettleFrom = Offset.zero;
  int _blobPressIndex = -1;
  Offset _blobDragStart = Offset.zero;
  bool _blobDragging = false;

  /// 轻点光斑的扩散波纹 + 表面高光进度（0→1，两枚光斑各自独立）。
  late final AnimationController _blobPulseTop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final AnimationController _blobPulseBottom = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  /// 光斑被按住时的轻微收缩（0→1）。
  late final AnimationController _blobPress = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 110),
  );

  void _triggerBlobPulse(int index) {
    if (index == 0) {
      _blobPulseTop.forward(from: 0);
    } else {
      _blobPulseBottom.forward(from: 0);
    }
  }

  void _onIconTapDown() {
    _press.forward();
  }

  void _onIconTapUp() {
    _press.reverse();
  }

  void _onIconTap() {
    _press.reverse();
    _pulse.forward(from: 0);
    _bounce.forward(from: 0);
  }

  /// 判断按下的位置落在哪个背景光斑（设计稿坐标）内：命中返回 0/1，否则 -1。
  /// 图标区域留给图标自己的点击/波浪，不触发光斑交互。
  ///
  /// 轻点：按住轻微收缩（_blobPress）+ 松手弹性回弹（_blobBounce）+
  /// 扩散波纹与表面高光（_blobPulseTop/Bottom）；拖动超过 6px 视为拖拽，
  /// 不触发点击弹跳与波纹。
  /// 当前画布上的光斑与图标命中矩形（build 时按手机/平板画布刷新）。
  Rect _iconRect = const Rect.fromLTWH(125, 190, 140, 140);
  Rect _blobTopRect = const Rect.fromLTWH(140, -160, 480, 390);
  Rect _blobBottomRect = const Rect.fromLTWH(-180, 660, 420, 345);

  int _blobAt(Offset local) {
    if (_iconRect.contains(local)) return -1;
    bool inEllipse(Rect rect) {
      final rx = rect.width / 2;
      final ry = rect.height / 2;
      final dx = (local.dx - rect.center.dx) / (rx * 1.15);
      final dy = (local.dy - rect.center.dy) / (ry * 1.15);
      return dx * dx + dy * dy <= 1.0;
    }

    if (inEllipse(_blobTopRect)) return 0;
    if (inEllipse(_blobBottomRect)) return 1;
    return -1;
  }

  void _onBlobSettleTick() {
    final eased = Curves.easeOutCubic.transform(_blobSettle.value);
    _blobDrag.value = Offset.lerp(_blobSettleFrom, Offset.zero, eased)!;
  }

  /// 按住光斑直接拖动：光斑跟手偏移（限制在 ±120px 内），松手弹性归位。
  void _onBlobPointerMove(Offset local) {
    final delta = local - _blobDragStart;
    if (!_blobDragging && delta.distance < 6) return;
    _blobDragging = true;
    _blobDrag.value = Offset(
      delta.dx.clamp(-120.0, 120.0),
      delta.dy.clamp(-120.0, 120.0),
    );
  }

  void _onBlobPointerUp() {
    if (_blobDragging) {
      _blobDragging = false;
      if (_blobDrag.value != Offset.zero) {
        _blobSettleFrom = _blobDrag.value;
        _blobSettle.forward(from: 0);
      }
    }
    _blobPressIndex = -1;
    _blobPress.reverse();
  }

  @override
  void initState() {
    super.initState();
    _settle.addListener(_onSettleTick);
    _blobSettle.addListener(_onBlobSettleTick);
  }

  void _onSettleTick() {
    final eased = Curves.easeOutCubic.transform(_settle.value);
    _drag.value = Offset.lerp(_settleFrom, Offset.zero, eased)!;
  }

  void _onPointerDown(PointerDownEvent e) {
    _settle.stop();
    _dragStart = e.localPosition;
    _dragging = false;
    // 直接按在光斑上：拖动由光斑跟手接管，按住时轻微收缩。
    final blob = _blobAt(e.localPosition);
    _blobPressIndex = blob;
    _blobDragStart = e.localPosition;
    _blobDragging = false;
    _blobSettle.stop();
    if (blob >= 0) {
      _blobIndex.value = blob;
      _blobPress.forward(from: 0);
    } else {
      _blobPress.reverse();
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (_blobPressIndex >= 0) {
      _onBlobPointerMove(e.localPosition);
      return;
    }
    final delta = e.localPosition - _dragStart;
    if (!_dragging && delta.distance < 6) return;
    _dragging = true;
    _drag.value = Offset(
      (delta.dx / 150).clamp(-1.0, 1.0),
      (delta.dy / 150).clamp(-1.0, 1.0),
    );
  }

  void _onPointerUp(PointerUpEvent e) {
    if (_blobPressIndex >= 0) {
      final blob = _blobPressIndex;
      final dragged = _blobDragging;
      _onBlobPointerUp();
      if (!dragged) {
        _blobIndex.value = blob;
        _blobBounce.forward(from: 0);
        _triggerBlobPulse(blob);
      }
      _releaseDrag();
      return;
    }
    _releaseDrag();
  }

  void _onPointerCancel(PointerCancelEvent e) {
    _onBlobPointerUp();
    _releaseDrag();
  }

  void _releaseDrag() {
    _dragging = false;
    if (_drag.value == Offset.zero) return;
    _settleFrom = _drag.value;
    _settle.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _settle.dispose();
    _pulse.dispose();
    _press.dispose();
    _bounce.dispose();
    _blobBounce.dispose();
    _blobIndex.dispose();
    _blobSettle.dispose();
    _blobDrag.dispose();
    _blobPress.dispose();
    _blobPulseTop.dispose();
    _blobPulseBottom.dispose();
    _drag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 启动阶段无外层 MaterialApp（main 先 runApp 本页），自包一层提供
    // Directionality/主题/i18n 基础设施；整体固定薄荷绿稿配色，不依赖 ThemeData。
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: [
        FlutterI18nDelegate(
          translationLoader: FileTranslationLoader(
            basePath: 'assets/l10n',
            fallbackFile: 'zh',
            useCountryCode: false,
          ),
        ),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh'), Locale('en')],
      home: Scaffold(
        backgroundColor: AppTokens.splashBg,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            if (!Breakpoints.isHandset(size)) {
              return _buildTabletCanvas(context, size);
            }
            _iconRect = const Rect.fromLTWH(125, 190, 140, 140);
            _blobTopRect = const Rect.fromLTWH(140, -160, 480, 390);
            _blobBottomRect = const Rect.fromLTWH(-180, 660, 420, 345);
            return Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: SplashBackdropPainter(
                    _controller,
                    blobBounce: _blobBounce,
                    blobIndex: _blobIndex,
                    blobDrag: _blobDrag,
                    blobPress: _blobPress,
                    pulseTop: _blobPulseTop,
                    pulseBottom: _blobPulseBottom,
                  ),
                ),
                Center(
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: MediaQuery.withNoTextScaling(
                      child: SizedBox(
                        width: splashDesignWidth,
                        height: splashDesignHeight,
                        child: Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: _onPointerDown,
                          onPointerMove: _onPointerMove,
                          onPointerUp: _onPointerUp,
                          onPointerCancel: _onPointerCancel,
                          child: SplashBody(
                            progress: widget.progress,
                            animation: _controller,
                            drag: _drag,
                            pulse: _pulse,
                            press: _press,
                            bounce: _bounce,
                            onIconTapDown: _onIconTapDown,
                            onIconTapUp: _onIconTapUp,
                            onIconTap: _onIconTap,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTabletCanvas(BuildContext context, Size size) {
    final landscape = size.width >= size.height;
    _iconRect = landscape
        ? const Rect.fromLTWH(501, 142, 192, 192)
        : const Rect.fromLTWH(321, 240, 192, 192);
    _blobTopRect = landscape
        ? const Rect.fromLTWH(740, -220, 640, 520)
        : const Rect.fromLTWH(420, -220, 640, 520);
    _blobBottomRect = landscape
        ? const Rect.fromLTWH(-200, 540, 560, 460)
        : const Rect.fromLTWH(-220, 860, 560, 460);
    final canvasW = landscape ? 1194.0 : 834.0;
    final canvasH = landscape ? 834.0 : 1194.0;
    return Center(
      child: FittedBox(
        fit: BoxFit.contain,
        child: MediaQuery.withNoTextScaling(
          child: SizedBox(
            width: canvasW,
            height: canvasH,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _onPointerDown,
              onPointerMove: _onPointerMove,
              onPointerUp: _onPointerUp,
              onPointerCancel: _onPointerCancel,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(
                    painter: SplashBackdropPainter(
                      _controller,
                      blobBounce: _blobBounce,
                      blobIndex: _blobIndex,
                      blobDrag: _blobDrag,
                      blobPress: _blobPress,
                      pulseTop: _blobPulseTop,
                      pulseBottom: _blobPulseBottom,
                      designSize: Size(canvasW, canvasH),
                      blobTopRect: _blobTopRect,
                      blobBottomRect: _blobBottomRect,
                    ),
                  ),
                  SplashTabletBody(
                    landscape: landscape,
                    progress: widget.progress,
                    animation: _controller,
                    drag: _drag,
                    pulse: _pulse,
                    press: _press,
                    bounce: _bounce,
                    onIconTapDown: _onIconTapDown,
                    onIconTapUp: _onIconTapUp,
                    onIconTap: _onIconTap,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
