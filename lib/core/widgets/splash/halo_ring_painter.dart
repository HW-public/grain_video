import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/splash/halo_dot.dart';
import 'package:grain_video/core/widgets/splash/halo_orbit.dart';
import 'package:grain_video/core/widgets/splash/splash_metrics.dart';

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
class HaloRingPainter extends CustomPainter {
  HaloRingPainter(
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

  static final List<HaloOrbit> _orbits = [
    HaloOrbit(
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
    HaloOrbit(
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
    HaloOrbit(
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
  static final List<HaloDot> _outerDots = [
    HaloDot(color: AppTokens.mint.primary, size: 0.78, phase: math.pi * 1.25),
    HaloDot(color: AppTokens.brandDeep, size: 0.67, phase: math.pi * 0.25),
  ];

  /// 前景层是否绘制（按椭圆局部坐标的纵向 sin(phi) 判定前后：
  /// 近端 = sin(phi) > 0，远端 = sin(phi) <= 0）。图标遮住中心区域，
  /// 轨道整体按图标圆心对齐，远端半圈落在图标之后、近端半圈压在图标之上。
  bool _isForeground(double sinPhi) => foreground ? sinPhi > 0 : sinPhi <= 0;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value * splashCycleSeconds;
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
  bool shouldRepaint(HaloRingPainter oldDelegate) =>
      oldDelegate.animation != animation ||
      oldDelegate.foreground != foreground ||
      oldDelegate.drag != drag ||
      oldDelegate.bounce != bounce;
}
