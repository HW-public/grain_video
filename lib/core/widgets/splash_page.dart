import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/core/theme/tokens.dart';

/// 启动页（Figma 320:14190，390×844 薄荷绿稿）：
/// 薄荷底 + 双光斑 + 光环环线 + 品牌胶囊/图标/名/标语 + 三张特性卡 +
/// 真实进度条与版本号。初始化完成后由 main 切换到 HeHeApp。
///
/// 环境动效：`blob-tr` / `blob-bl` 缓慢漂移呼吸，`halo-ring` 多条天体轨道
/// 环绕中心运行（环心公转 + 椭圆轨道进动 + 行星绕行 + 呼吸/高光弧/脉冲圈，
/// 见 `_HaloRingPainter`）。系统开启「减弱动效」时停在静态首帧。
class SplashPage extends StatefulWidget {
  const SplashPage({super.key, this.progress});

  /// 真实预加载进度（0~1，main 分阶段汇报）；null 走循环假进度兜底。
  final ValueNotifier<double>? progress;

  /// 设计稿基准尺寸（Figma 320:14190）。
  static const double _designWidth = 390;
  static const double _designHeight = 844;

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with TickerProviderStateMixin {
  /// 所有环境动效共用一个基准周期（36s），各部件按整数谐波取周期，
  /// 保证整条时间线首尾无缝循环。
  static const double _cycleSeconds = 36;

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
  int _blobAt(Offset local) {
    const iconRect = Rect.fromLTWH(125, 190, 140, 140);
    if (iconRect.contains(local)) return -1;
    bool inEllipse(Rect rect) {
      final rx = rect.width / 2;
      final ry = rect.height / 2;
      final dx = (local.dx - rect.center.dx) / (rx * 1.15);
      final dy = (local.dy - rect.center.dy) / (ry * 1.15);
      return dx * dx + dy * dy <= 1.0;
    }

    if (inEllipse(const Rect.fromLTWH(140, -160, 480, 390))) return 0;
    if (inEllipse(const Rect.fromLTWH(-180, 660, 420, 345))) return 1;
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
    // Directionality/主题基础设施；整体固定薄荷绿稿配色，不依赖 ThemeData。
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: AppTokens.splashBg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: _SplashBackdropPainter(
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
                    width: SplashPage._designWidth,
                    height: SplashPage._designHeight,
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: _onPointerDown,
                      onPointerMove: _onPointerMove,
                      onPointerUp: _onPointerUp,
                      onPointerCancel: _onPointerCancel,
                      child: _SplashBody(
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
        ),
      ),
    );
  }
}

/// 双光斑背景：按设计稿 390×844 归一化坐标铺满整个窗口（桌面/平板不裁边）。
///
/// 循环动效（基准 36s 无缝循环）：
/// - `blob-tr`（18s/圈）：绕中心小椭圆漂移 + 呼吸缩放，向右上轻推；
/// - `blob-bl`（12s/圈）：反向漂移 + 呼吸缩放，与右上光斑错相位。
/// 位移/缩放幅度都很小（光斑是背景氛围，不能抢前景内容）。
///
/// 交互：
/// - 轻点：按住的轻微收缩 + 松手弹性回弹 + 沿光斑椭圆轮廓向外扩散的
///   同色波纹 + 表面一道柔和高光斜扫；
/// - 按住拖动：光斑跟手偏移（夹在 ±120 设计像素内），松手缓动归位，
///   拖动期间不驱动天体系统。
class _SplashBackdropPainter extends CustomPainter {
  _SplashBackdropPainter(
    this.animation, {
    required this.blobBounce,
    required this.blobIndex,
    required this.blobDrag,
    required this.blobPress,
    required this.pulseTop,
    required this.pulseBottom,
  }) : super(
         repaint: Listenable.merge([
           animation,
           blobBounce,
           blobIndex,
           blobDrag,
           blobPress,
           pulseTop,
           pulseBottom,
         ]),
       );

  final Animation<double> animation;
  final Animation<double> blobBounce;
  final ValueListenable<int> blobIndex;

  /// 按住光斑拖动时的位移（设计稿像素）。
  final ValueListenable<Offset> blobDrag;

  /// 光斑按住收缩进度（0→1）。
  final Animation<double> blobPress;

  /// 两枚光斑轻点后的波纹/高光进度（0→1）。
  final Animation<double> pulseTop;
  final Animation<double> pulseBottom;

  /// 点击某光斑时的弹跳缩放：elasticOut 回弹，幅度轻微。
  double _bounceScale(int index) {
    if (blobIndex.value != index) return 1.0;
    final b = blobBounce.value;
    if (b <= 0 || b >= 1) return 1.0;
    return 1.0 + 0.055 * (Curves.elasticOut.transform(b) - 1);
  }

  void _paintBlob(
    Canvas canvas,
    double sx,
    double sy,
    Rect designRect,
    Color color, {
    required double dx,
    required double dy,
    required double scale,
    required double rotation,
    required Offset drag,
    required double press,
    required Animation<double> pulse,
  }) {
    final rect = Rect.fromLTWH(
      designRect.left * sx,
      designRect.top * sy,
      designRect.width * sx,
      designRect.height * sy,
    );
    final center = rect.center;
    final centerX = center.dx + (dx + drag.dx) * sx;
    final centerY = center.dy + (dy + drag.dy) * sy;
    canvas.save();
    canvas.translate(centerX, centerY);
    canvas.rotate(rotation);

    // 光斑本体（按住时轻微收缩）。
    canvas.save();
    canvas.scale(scale * (1 - 0.025 * press));
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: rect.width,
        height: rect.height,
      ),
      Paint()..color = color,
    );
    canvas.restore();

    // 轻点波纹：沿光斑椭圆轮廓向外扩散两圈，越往外越大越淡。
    final p = pulse.value;
    if (p > 0 && p < 1) {
      for (var i = 0; i < 2; i++) {
        final ringProgress = (p * 1.2 - i * 0.24).clamp(0.0, 1.0);
        if (ringProgress <= 0 || ringProgress >= 1) continue;
        final inflate = 1 + 34 * Curves.easeOutCubic.transform(ringProgress);
        final alpha = (1 - ringProgress) * (1 - p) * 0.55;
        if (alpha <= 0.005) continue;
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: rect.width * scale + inflate * 2,
            height: rect.height * scale + inflate * 2,
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6 - 1.2 * ringProgress
            ..color = AppTokens.mint.primary.withValues(alpha: alpha),
        );
      }
      // 表面高光：一道柔和斜向亮带从左上扫到右下（叠在光斑内）。
      final sweep = ((p - 0.12) / 0.62).clamp(0.0, 1.0);
      if (sweep > 0 && sweep < 1) {
        final eased = Curves.easeInOutCubic.transform(sweep);
        final shineAlpha = math.sin(eased * math.pi) * 0.22;
        if (shineAlpha > 0.005) {
          final w = rect.width * scale;
          final h = rect.height * scale;
          canvas.save();
          canvas.clipPath(
            Path()..addOval(
              Rect.fromCenter(center: Offset.zero, width: w, height: h),
            ),
          );
          final bandWidth = w * 0.32;
          final bandCenter = w * (-0.55 + 2.1 * eased);
          final path = Path()
            ..moveTo(bandCenter - bandWidth, -h * 0.55)
            ..lineTo(bandCenter + bandWidth * 0.35, -h * 0.55)
            ..lineTo(bandCenter + bandWidth * 1.35, h * 0.55)
            ..lineTo(bandCenter - bandWidth * 0.05, h * 0.55)
            ..close();
          canvas.drawPath(
            path,
            Paint()
              ..shader =
                  LinearGradient(
                    colors: [
                      Colors.white.withValues(alpha: 0),
                      Colors.white.withValues(alpha: shineAlpha),
                      Colors.white.withValues(alpha: 0),
                    ],
                    stops: const [0.2, 0.5, 0.8],
                  ).createShader(
                    Rect.fromLTWH(
                      bandCenter - bandWidth,
                      -h * 0.55,
                      bandWidth * 2.4,
                      h * 1.1,
                    ),
                  ),
          );
          canvas.restore();
        }
      }
    }

    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value * _SplashPageState._cycleSeconds;
    final sx = size.width / SplashPage._designWidth;
    final sy = size.height / SplashPage._designHeight;
    final drag = blobDrag.value;
    final press = blobPress.value;

    // 右上光斑：18s 一圈。
    const topPeriod = 18.0;
    final topPhase = 2 * math.pi * (t / topPeriod);
    _paintBlob(
      canvas,
      sx,
      sy,
      const Rect.fromLTWH(140, -160, 480, 390),
      AppTokens.splashBlobTop,
      dx: 14 * math.cos(topPhase),
      dy: 9 * math.sin(topPhase),
      scale: (1 + 0.035 * math.sin(topPhase + math.pi / 4)) * _bounceScale(0),
      rotation: 0.02 * math.sin(topPhase),
      drag: blobIndex.value == 0 ? drag : Offset.zero,
      press: blobIndex.value == 0 ? press : 0,
      pulse: pulseTop,
    );

    // 左下光斑：12s 一圈，反向漂移。
    const bottomPeriod = 12.0;
    final bottomPhase = -2 * math.pi * (t / bottomPeriod);
    _paintBlob(
      canvas,
      sx,
      sy,
      const Rect.fromLTWH(-180, 660, 420, 345),
      AppTokens.splashBlobBottom,
      dx: 12 * math.cos(bottomPhase),
      dy: 11 * math.sin(bottomPhase),
      scale:
          (1 + 0.045 * math.sin(bottomPhase + math.pi / 3)) * _bounceScale(1),
      rotation: 0.02 * math.sin(bottomPhase),
      drag: blobIndex.value == 1 ? drag : Offset.zero,
      press: blobIndex.value == 1 ? press : 0,
      pulse: pulseBottom,
    );
  }

  @override
  bool shouldRepaint(_SplashBackdropPainter oldDelegate) =>
      oldDelegate.animation != animation ||
      oldDelegate.blobBounce != blobBounce ||
      oldDelegate.blobIndex != blobIndex ||
      oldDelegate.blobDrag != blobDrag ||
      oldDelegate.blobPress != blobPress ||
      oldDelegate.pulseTop != pulseTop ||
      oldDelegate.pulseBottom != pulseBottom;
}

/// 光环「多个天体轨道」动效（基准 36s 无缝循环），轨道系统以品牌图标为圆心：
/// - 分两层绘制：`foreground: false` 画远端半圈（在图标之后），
///   `foreground: true` 画近端半圈（叠在图标之前），图标处在轨道之中；
/// - 最外环：倾斜椭圆轨道做缓慢进动（36s 一圈），与内圈同一套空间旋转
///   方式；近端略粗略亮、远端略细略淡但始终可见；叠 4.5s 呼吸透明度与
///   同平面外扩脉冲椭圆。设计稿两枚外侧圆点（halo-dot-tl / halo-dot-br）
///   改为在环外一圈同心轨道上随环同面绕行，互为对侧；
/// - 内侧三条椭圆轨道倾角各异、缓慢进动（18s / 12s / 9s 一轮），
///   轨道上各有一颗行星沿椭圆运行，近处更亮更大；
/// - 环心 9s 一圈 4px 公转 + 整体 ±2.3° 轻摆。
class _HaloRingPainter extends CustomPainter {
  _HaloRingPainter(
    this.animation, {
    required this.foreground,
    required this.drag,
    required this.bounce,
  }) : super(repaint: Listenable.merge([animation, drag, bounce]));

  final Animation<double> animation;

  /// true 画近端半圈（在图标之上），false 画远端半圈（在图标之后）。
  final bool foreground;

  /// 用户拖拽偏移（-1..1），驱动天体系统整体倾斜/缩放。
  final ValueListenable<Offset> drag;

  /// 轻点图标弹性回弹进度（0→1），驱动天体系统轻微「弹一下」。
  final Animation<double> bounce;

  static const double _breathPeriod = 4.5;
  static const double _orbitPeriod = 9;
  static const double _swayPeriod = 9;
  static const double _ripplePeriod = 4.5;

  /// 最外环：倾斜椭圆（压扁 0.56）绕屏面缓慢进动，与内圈同一套运动方式。
  static const double _outerFlatten = 0.56;
  static const double _outerTilt = -0.4;
  static const double _outerPrecessionPeriod = 36;
  static const double _outerPrecessionDirection = -1;

  /// 两枚外侧圆点所在同心轨道：半径为主环的 164/150（设计稿位置），
  /// 绕行周期 18s，相位相差半圈（tl 在左上、br 在右下）。
  static const double _dotOrbitRatio = 164 / 150;
  static const double _dotOrbitPeriod = 18;

  static final List<_HaloOrbit> _orbits = [
    _HaloOrbit(
      ratio: 0.94,
      flatten: 0.40,
      tilt: 0.5,
      precessionPeriod: 18,
      precessionDirection: 1,
      pitchAmp: 0.16,
      pitchPeriod: 18,
      planetPeriod: 9,
      planetPhase: 0.10,
      planetColor: AppTokens.mint.primary,
      planetSize: 0.9,
    ),
    _HaloOrbit(
      ratio: 0.80,
      flatten: 0.52,
      tilt: -0.9,
      precessionPeriod: 12,
      precessionDirection: -1,
      pitchAmp: 0.20,
      pitchPeriod: 12,
      planetPeriod: 12,
      planetPhase: 0.45,
      planetColor: AppTokens.brandDeep,
      planetSize: 0.75,
    ),
    _HaloOrbit(
      ratio: 0.64,
      flatten: 0.36,
      tilt: 1.3,
      precessionPeriod: 9,
      precessionDirection: 1,
      pitchAmp: 0.14,
      pitchPeriod: 9,
      planetPeriod: 18,
      planetPhase: 0.70,
      planetColor: AppTokens.mint.primary,
      planetSize: 0.63,
    ),
  ];

  /// 两枚外侧圆点（设计稿 halo-dot-tl / halo-dot-br），位于最外环外侧
  /// 同心轨道（半径比 164/150），相位相差半圈互为对侧。
  static final List<_HaloDot> _outerDots = [
    _HaloDot(color: AppTokens.mint.primary, size: 0.78, phase: math.pi * 1.25),
    _HaloDot(color: AppTokens.brandDeep, size: 0.67, phase: math.pi * 0.25),
  ];

  /// 前景层是否绘制（按椭圆局部坐标的纵向 sin(phi) 判定前后：
  /// 近端 = sin(phi) > 0，远端 = sin(phi) <= 0）。图标遮住中心区域，
  /// 轨道整体按图标圆心对齐，远端半圈落在图标之后、近端半圈压在图标之上。
  bool _isForeground(double sinPhi) => foreground ? sinPhi > 0 : sinPhi <= 0;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value * _SplashPageState._cycleSeconds;
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 0.75;

    // 环心公转：半径 4px 的小圆周（36s 内 4 圈）。
    final orbit = 2 * math.pi * t / _orbitPeriod;
    final cx = center.dx + 4 * math.cos(orbit);
    final cy = center.dy + 4 * math.sin(orbit);

    // 整体轻摆：±2.3°（多环自身已有天体进动，整体只做轻微摆动）。
    final swayPhase = 2 * math.pi * t / _swayPeriod;
    final tilt = 0.04 * math.sin(swayPhase + math.pi / 2);

    // 呼吸：0→1→0 的平滑起伏（cos 相位）。
    final breath = 0.5 - 0.5 * math.cos(2 * math.pi * t / _breathPeriod);
    final ringRadius = radius * (1 + 0.03 * (breath - 0.5));

    // 天体系统整体放大 6 倍（以图标圆心为基准等比缩放半径、行星与线宽）。
    const systemScale = 6.0;
    final dragValue = drag.value;
    final bounceValue = bounce.value;
    final elastic = bounceValue == 0
        ? 1.0
        : Curves.elasticOut.transform(bounceValue);
    // 轻点弹性回弹：行星与外侧圆点在弹跳瞬间轻微放大并回弹。
    final planetPop = 1 + 0.25 * (elastic - 1).abs();
    final dotPop = 1 + 0.18 * (elastic - 1).abs();
    canvas.save();
    canvas.translate(center.dx, center.dy);
    // 拖拽交互：天体系统整体倾斜/缩放跟随手指偏移（松手回弹归零）。
    canvas.rotate(dragValue.dx * 0.10);
    final scaleBoost =
        (1 + dragValue.distance * 0.06 - dragValue.dy * 0.04) *
        (0.985 + 0.03 * elastic);
    canvas.scale(systemScale * scaleBoost);
    canvas.translate(-center.dx, -center.dy);

    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(tilt);

    // 最外环的进动角（36s 一圈，与基准周期同步，首尾无缝）。
    final outerTilt =
        _outerTilt +
        _outerPrecessionDirection * 2 * math.pi * t / _outerPrecessionPeriod;

    // 外扩脉冲椭圆：与最外环同平面同倾角，半相位起步，0.92→1.12 倍
    // 主环半径，二次淡出；同样按前后半圈分层。
    final ripple = ((t / _ripplePeriod) + 0.5) % 1.0;
    final rippleAlpha = 0.32 * (1 - ripple) * (1 - ripple);
    if (rippleAlpha > 0.01) {
      final rippleA = ringRadius * (1 + 0.12 * ripple);
      canvas.save();
      canvas.rotate(outerTilt);
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset.zero,
          width: 2 * rippleA,
          height: 2 * rippleA * _outerFlatten,
        ),
        foreground ? 0 : math.pi,
        math.pi,
        false,
        Paint()
          ..color = AppTokens.splashHalo.withValues(alpha: rippleAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.2,
      );
      canvas.restore();
    }

    // 内侧三条椭圆天体轨道 + 绕行行星（按前后半圈分开画）。
    for (final o in _orbits) {
      final a = ringRadius * o.ratio;
      // 3D 俯仰：轨道平面绕横向轴来回摇摆，压扁比例周期性变化（不再是
      // 固定压扁的平面椭圆），近端更粗更亮、远端更细更淡。
      final pitch = 2 * math.pi * t / o.pitchPeriod;
      final flatten = (o.flatten + o.pitchAmp * math.sin(pitch)).clamp(
        0.16,
        0.9,
      );
      final b = a * flatten;
      final orbitTilt =
          o.tilt + o.precessionDirection * 2 * math.pi * t / o.precessionPeriod;
      final depthFactor = (0.5 + 0.5 * math.sin(pitch)).clamp(0.0, 1.0);

      canvas.save();
      canvas.rotate(orbitTilt);
      final orbitRect = Rect.fromCenter(
        center: Offset.zero,
        width: 2 * a,
        height: 2 * b,
      );
      canvas.drawArc(
        orbitRect,
        foreground ? 0 : math.pi,
        math.pi,
        false,
        Paint()
          ..color = AppTokens.splashHalo.withValues(
            alpha: (foreground ? 0.9 : 0.6) * (0.8 + 0.2 * depthFactor),
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.18 + 0.1 * depthFactor,
      );
      canvas.restore();

      // 行星沿椭圆轨道运行：phi 处近端更亮更大，模拟进出层次；
      // 只在本层对应的半圈绘制（远半圈在图标后、近半圈在图标前）。
      final phi = 2 * math.pi * (t / o.planetPeriod + o.planetPhase);
      final sinPhi = math.sin(phi);
      if (_isForeground(sinPhi)) {
        final lx = a * math.cos(phi);
        final ly = b * sinPhi;
        final px = lx * math.cos(orbitTilt) - ly * math.sin(orbitTilt);
        final py = lx * math.sin(orbitTilt) + ly * math.cos(orbitTilt);
        final depth = (0.5 + 0.5 * sinPhi).clamp(0.0, 1.0);
        canvas.drawCircle(
          Offset(px, py),
          o.planetSize * (0.75 + 0.25 * depth) * planetPop,
          Paint()..color = o.planetColor.withValues(alpha: 0.45 + 0.55 * depth),
        );
      }
    }

    // 最外环本体：与内圈同款的倾斜椭圆进动（36s 绕行一圈），
    // 叠 4.5s 呼吸透明度；近端略粗略亮、远端略细略淡但始终可见。
    final outerA = ringRadius;
    final outerB = ringRadius * _outerFlatten;
    final breatheAlpha = 0.78 + 0.22 * breath;
    canvas.save();
    canvas.rotate(outerTilt);
    final ringRect = Rect.fromCenter(
      center: Offset.zero,
      width: 2 * outerA,
      height: 2 * outerB,
    );
    // 椭圆描边按前后半圈拆两段：远半圈（上半）略淡略细，近半圈（下半）
    // 略实略粗；每层只画自己那一半，图标夹在两半之间。
    if (foreground) {
      canvas.drawArc(
        ringRect,
        0,
        math.pi,
        false,
        Paint()
          ..color = AppTokens.splashHalo.withValues(alpha: 0.92 * breatheAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.3,
      );
    } else {
      canvas.drawArc(
        ringRect,
        math.pi,
        math.pi,
        false,
        Paint()
          ..color = AppTokens.splashHalo.withValues(alpha: 0.62 * breatheAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.2,
      );
    }
    canvas.restore();

    // 两枚外侧圆点（halo-dot-tl / halo-dot-br）：在环外同心椭圆轨道上
    // 与最外环同平面绕行（18s 一圈），互为对侧；近端略大略亮。
    const dotRadius = _dotOrbitRatio;
    for (final dot in _outerDots) {
      final phi =
          dot.phase +
          2 * math.pi * _outerPrecessionDirection * t / _dotOrbitPeriod;
      final sinPhi = math.sin(phi);
      if (!_isForeground(sinPhi)) continue;
      final lx = ringRadius * dotRadius * math.cos(phi);
      final ly = ringRadius * dotRadius * _outerFlatten * sinPhi;
      final cosT = math.cos(outerTilt);
      final sinT = math.sin(outerTilt);
      final px = lx * cosT - ly * sinT;
      final py = lx * sinT + ly * cosT;
      final depth = (0.5 + 0.5 * sinPhi).clamp(0.0, 1.0);
      canvas.drawCircle(
        Offset(px, py),
        dot.size * (0.82 + 0.18 * depth) * dotPop,
        Paint()..color = dot.color.withValues(alpha: 0.72 + 0.28 * depth),
      );
    }

    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HaloRingPainter oldDelegate) =>
      oldDelegate.animation != animation ||
      oldDelegate.foreground != foreground ||
      oldDelegate.drag != drag ||
      oldDelegate.bounce != bounce;
}

/// 一条天体轨道参数：相对主环半径的比例、压扁系数、初始倾角、
/// 进动周期/方向，以及沿轨行星的周期/相位/颜色/大小。
class _HaloOrbit {
  const _HaloOrbit({
    required this.ratio,
    required this.flatten,
    required this.tilt,
    required this.precessionPeriod,
    required this.precessionDirection,
    required this.pitchAmp,
    required this.pitchPeriod,
    required this.planetPeriod,
    required this.planetPhase,
    required this.planetColor,
    required this.planetSize,
  });

  final double ratio;
  final double flatten;
  final double tilt;
  final double precessionPeriod;
  final double precessionDirection;

  /// 俯仰幅度与周期：轨道平面绕横向轴摇摆，改变压扁比例（3D 感）。
  final double pitchAmp;
  final double pitchPeriod;
  final double planetPeriod;
  final double planetPhase;
  final Color planetColor;
  final double planetSize;
}

/// 最外环外侧同心轨道上的一枚圆点。
class _HaloDot {
  const _HaloDot({
    required this.color,
    required this.size,
    required this.phase,
  });

  final Color color;
  final double size;
  final double phase;
}

/// 前景内容：全部按设计稿 390×844 绝对坐标定位（FittedBox 等比缩放适配）。
class _SplashBody extends StatelessWidget {
  const _SplashBody({
    required this.progress,
    required this.animation,
    required this.drag,
    required this.pulse,
    required this.press,
    required this.bounce,
    required this.onIconTapDown,
    required this.onIconTapUp,
    required this.onIconTap,
  });

  final ValueNotifier<double>? progress;
  final Animation<double> animation;
  final ValueListenable<Offset> drag;
  final Animation<double> pulse;
  final Animation<double> press;
  final Animation<double> bounce;
  final VoidCallback onIconTapDown;
  final VoidCallback onIconTapUp;
  final VoidCallback onIconTap;

  static const _features = [
    (_FeatIcon.play, '多源聚合', '番剧 · 漫画 · 小说'),
    (_FeatIcon.extension, '扩展生态', '社区插件即装即用'),
    (_FeatIcon.download, '离线下载', '缓存剧集随时观看'),
  ];

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // 品牌图标：圆角 44 + 底部绿色投影。轻点限定在图标区域内：
        // 按下轻微收缩 + 松手弹性回弹，同时沿圆角轮廓向外扩散水波纹，
        // 表面扫过一道斜向高光。
        Positioned(
          left: 125,
          top: 190,
          width: 140,
          height: 140,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => onIconTapDown(),
            onTapUp: (_) => onIconTapUp(),
            onTapCancel: onIconTapUp,
            onTap: onIconTap,
            child: AnimatedBuilder(
              animation: Listenable.merge([bounce, press]),
              builder: (context, child) {
                final b = bounce.value;
                final elastic = b == 0 ? 1.0 : Curves.elasticOut.transform(b);
                // 按下缩到 0.96，松手后弹性回弹（先略微放大再回落）。
                final pressScale = 1 - 0.04 * press.value;
                final bounceScale = b == 0 ? 1.0 : 0.96 + 0.04 * elastic;
                return Transform.scale(
                  scale: pressScale * bounceScale,
                  child: child,
                );
              },
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // 图标本体 + 底部绿色投影。
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(44),
                        boxShadow: [
                          BoxShadow(
                            color: AppTokens.mint.primarySoft.withValues(
                              alpha: 0.3,
                            ),
                            blurRadius: 32,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(44),
                        child: Image.asset(
                          'assets/brand/mint.png',
                          width: 140,
                          height: 140,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  ),
                  // 沿圆角轮廓向外扩散的两圈水波纹（画在图标外侧，
                  // 不裁剪，能看到圆角矩形轮廓的波浪）。
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _IconRipplePainter(animation: pulse),
                      ),
                    ),
                  ),
                  // 图标表面斜向高光扫过（裁剪在图标圆角内）。
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(44),
                        child: CustomPaint(
                          painter: _IconShinePainter(animation: pulse),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // 品牌名。
        const Positioned(
          left: 0,
          top: 352,
          width: 390,
          height: 34,
          child: Text(
            '禾禾影视',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              height: 34 / 28,
              color: AppTokens.brandDeep,
            ),
          ),
        ),
        // 标语。
        const Positioned(
          left: 0,
          top: 394,
          width: 390,
          height: 15,
          child: Text(
            '追剧 · 追番 · 追漫 · 一站式聚合',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w400,
              height: 15 / 12.5,
              color: AppTokens.textSecondary,
            ),
          ),
        ),
        // 三张特性卡。
        for (var i = 0; i < _features.length; i++)
          Positioned(
            left: 32,
            top: 444 + i * 86,
            width: 326,
            height: 72,
            child: _FeatureCard(
              icon: _features[i].$1,
              title: _features[i].$2,
              subtitle: _features[i].$3,
            ),
          ),
        // 真实进度条。
        Positioned(
          left: 85,
          top: 728,
          width: 220,
          height: 5,
          child: _SplashBar(progress: progress),
        ),
        // 加载提示。
        const Positioned(
          left: 0,
          top: 748,
          width: 390,
          height: 15,
          child: Text(
            '正在为你准备片库…',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              height: 15 / 12,
              color: AppTokens.textTertiary,
            ),
          ),
        ),
        // 版本号（设计稿末尾「基于开源项目」字样按项目约定不展示）。
        Positioned(
          left: 0,
          top: 810,
          width: 390,
          height: 14,
          child: FutureBuilder<String>(
            future: AppUpdater.currentVersion(),
            builder: (context, snapshot) {
              final version = snapshot.data ?? AppUpdater.cachedVersion;
              return Text(
                '禾禾影视${version.isEmpty ? '' : ' v$version'}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w400,
                  height: 14 / 11.5,
                  color: AppTokens.splashVersion,
                ),
              );
            },
          ),
        ),
        // 光环环线（置于最上层：天体轨道与行星运动叠在卡片、文字之上）。
        // IgnorePointer：光环只是装饰，不能拦截下方图标的点击命中。
        Positioned(
          left: 45,
          top: 110,
          width: 300,
          height: 300,
          child: IgnorePointer(
            child: CustomPaint(
              painter: _HaloRingPainter(
                animation,
                foreground: false,
                drag: drag,
                bounce: bounce,
              ),
            ),
          ),
        ),
        Positioned(
          left: 45,
          top: 110,
          width: 300,
          height: 300,
          child: IgnorePointer(
            child: CustomPaint(
              painter: _HaloRingPainter(
                animation,
                foreground: true,
                drag: drag,
                bounce: bounce,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 轻点图标：沿图标圆角轮廓向外扩散的两圈水波纹。
/// 画在图标外侧（不裁剪），越往外越大、越淡，形成「水面荡开」的感觉。
class _IconRipplePainter extends CustomPainter {
  _IconRipplePainter({required this.animation}) : super(repaint: animation);

  final Animation<double> animation;

  static const double _radius = 44;
  static const int _rings = 2;

  @override
  void paint(Canvas canvas, Size size) {
    final progress = animation.value;
    if (progress <= 0 || progress >= 1) return;
    final center = size.center(Offset.zero);
    for (var i = 0; i < _rings; i++) {
      final ringProgress = (progress * 1.25 - i * 0.22).clamp(0.0, 1.0);
      if (ringProgress <= 0 || ringProgress >= 1) continue;
      final inflate = 2 + 16 * Curves.easeOutCubic.transform(ringProgress);
      final alpha = (1 - ringProgress) * (1 - progress) * 0.42;
      if (alpha <= 0.01) continue;
      final rect = Rect.fromCenter(
        center: center,
        width: size.width + inflate * 2,
        height: size.height + inflate * 2,
      );
      final rrect = RRect.fromRectAndRadius(
        rect,
        Radius.circular(_radius + inflate),
      );
      canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4 - 1.0 * ringProgress
          ..color = AppTokens.mint.primary.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(_IconRipplePainter oldDelegate) =>
      oldDelegate.animation != animation;
}

/// 轻点图标：一道柔和的斜向高光从左上到右下扫过图标表面。
class _IconShinePainter extends CustomPainter {
  _IconShinePainter({required this.animation}) : super(repaint: animation);

  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    final progress = animation.value;
    if (progress <= 0 || progress >= 1) return;
    // 高光在 0.15→0.75 进度内扫过，之后淡出。
    final sweep = ((progress - 0.15) / 0.6).clamp(0.0, 1.0);
    if (sweep <= 0 || sweep >= 1) return;
    final eased = Curves.easeInOutCubic.transform(sweep);
    final alpha = math.sin(eased * math.pi) * 0.30;
    if (alpha <= 0.01) return;
    // 斜向高光带：从图标左侧外扫到右侧外。
    final bandWidth = size.width * 0.35;
    final centerX = size.width * (-0.35 + 1.7 * eased);
    final path = Path()
      ..moveTo(centerX - bandWidth, -size.height * 0.1)
      ..lineTo(centerX + bandWidth * 0.4, -size.height * 0.1)
      ..lineTo(centerX + bandWidth * 1.4, size.height * 1.1)
      ..lineTo(centerX - bandWidth * 0.1, size.height * 1.1)
      ..close();
    final paint = Paint()
      ..shader =
          LinearGradient(
            colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: alpha),
              Colors.white.withValues(alpha: 0),
            ],
            stops: const [0.25, 0.5, 0.75],
          ).createShader(
            Rect.fromLTWH(centerX - bandWidth, 0, bandWidth * 2.8, size.height),
          );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_IconShinePainter oldDelegate) =>
      oldDelegate.animation != animation;
}

/// 特性卡：白底 r14；左侧 40 圆底图标 + 标题/副标题。
class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final _FeatIcon icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTokens.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 16,
            top: 16,
            width: 40,
            height: 40,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTokens.mint.primaryContainer,
              ),
              child: Center(
                child: CustomPaint(
                  size: const Size.square(22),
                  painter: _FeatIconPainter(icon),
                ),
              ),
            ),
          ),
          Positioned(
            left: 72,
            top: 15,
            width: 236,
            height: 16,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 16 / 13,
                color: AppTokens.textPrimary,
              ),
            ),
          ),
          Positioned(
            left: 72,
            top: 40,
            width: 236,
            height: 13,
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w400,
                height: 13 / 11,
                color: AppTokens.textTertiary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _FeatIcon { play, extension, download }

/// 特性图标自绘（路径逐值取自 Figma 320:14204/14212/14227，
/// viewBox 22×22，描边 1.65 品牌深绿）。
class _FeatIconPainter extends CustomPainter {
  const _FeatIconPainter(this.icon);

  final _FeatIcon icon;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 22;
    canvas.save();
    canvas.scale(scale);
    final stroke = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65;
    final fill = Paint()
      ..color = AppTokens.brandDeep
      ..style = PaintingStyle.fill;
    switch (icon) {
      case _FeatIcon.play:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(2.29167, 3.6665, 19.7083, 15.5832),
            const Radius.circular(2.29167),
          ),
          stroke,
        );
        final play = Path()
          ..moveTo(9.16667, 7.7915)
          ..lineTo(13.2917, 10.0832)
          ..lineTo(9.16667, 12.3748)
          ..close();
        canvas.drawPath(play, fill);
        canvas.drawLine(
          const Offset(7.33333, 18.7915),
          const Offset(14.6667, 18.7915),
          Paint()
            ..color = AppTokens.brandDeep
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.65
            ..strokeCap = StrokeCap.round,
        );
      case _FeatIcon.extension:
        for (final rect in const [
          Rect.fromLTRB(2.75, 2.75, 9.625, 9.625),
          Rect.fromLTRB(2.75, 12.375, 9.625, 19.25),
          Rect.fromLTRB(12.375, 12.375, 19.25, 19.25),
        ]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(1.65)),
            stroke,
          );
        }
        final roundStroke = Paint()
          ..color = AppTokens.brandDeep
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.65
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          const Offset(15.8125, 2.75),
          const Offset(15.8125, 9.625),
          roundStroke,
        );
        canvas.drawLine(
          const Offset(12.375, 6.1875),
          const Offset(19.25, 6.1875),
          roundStroke,
        );
      case _FeatIcon.download:
        final path = Path()
          ..moveTo(11, 3.2085)
          ..lineTo(11, 13.2918)
          ..moveTo(7.15, 9.90016)
          ..lineTo(11, 13.7502)
          ..lineTo(14.85, 9.90016)
          ..moveTo(4.125, 15.1252)
          ..lineTo(4.125, 17.1418)
          ..cubicTo(4.125, 17.5794, 4.29884, 17.9991, 4.60827, 18.3086)
          ..cubicTo(4.91771, 18.618, 5.33739, 18.7918, 5.775, 18.7918)
          ..lineTo(16.225, 18.7918)
          ..cubicTo(16.6626, 18.7918, 17.0823, 18.618, 17.3917, 18.3086)
          ..cubicTo(17.7012, 17.9991, 17.875, 17.5794, 17.875, 17.1418)
          ..lineTo(17.875, 15.1252);
        canvas.drawPath(
          path,
          Paint()
            ..color = AppTokens.brandDeep
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.65
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FeatIconPainter oldDelegate) => oldDelegate.icon != icon;
}

/// 启动页加载条：有真进度时平滑追赶（300ms 补间），
/// 无真进度（兜底/测试）退回 0→90% 循环动画。
class _SplashBar extends StatelessWidget {
  const _SplashBar({required this.progress});

  final ValueNotifier<double>? progress;

  @override
  Widget build(BuildContext context) {
    final notifier = progress;
    if (notifier != null) {
      return ValueListenableBuilder<double>(
        valueListenable: notifier,
        builder: (context, value, _) => TweenAnimationBuilder<double>(
          tween: Tween(end: value.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 300),
          builder: (context, v, _) => _track(v),
        ),
      );
    }
    return const _LoopFill();
  }

  Widget _track(double fraction) {
    return Container(
      decoration: BoxDecoration(
        color: AppTokens.splashTrack,
        borderRadius: BorderRadius.circular(2.5),
      ),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: fraction,
        child: Container(
          decoration: BoxDecoration(
            color: AppTokens.mint.primary,
            borderRadius: BorderRadius.circular(2.5),
          ),
        ),
      ),
    );
  }
}

/// 兜底循环填充（无真进度源时）：0.15→0.85 往返。
class _LoopFill extends StatefulWidget {
  const _LoopFill();

  @override
  State<_LoopFill> createState() => _LoopFillState();
}

class _LoopFillState extends State<_LoopFill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Container(
        decoration: BoxDecoration(
          color: AppTokens.splashTrack,
          borderRadius: BorderRadius.circular(2.5),
        ),
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: 0.15 + _controller.value * 0.7,
          child: Container(
            decoration: BoxDecoration(
              color: AppTokens.mint.primary,
              borderRadius: BorderRadius.circular(2.5),
            ),
          ),
        ),
      ),
    );
  }
}
