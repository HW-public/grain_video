import 'package:flutter/foundation.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/core/widgets/splash/feat_icon.dart';
import 'package:grain_video/core/widgets/splash/halo_ring_painter.dart';
import 'package:grain_video/core/widgets/splash/icon_ripple_painter.dart';
import 'package:grain_video/core/widgets/splash/icon_shine_painter.dart';
import 'package:grain_video/core/widgets/splash/splash_bar.dart';
import 'package:grain_video/core/widgets/splash/splash_feature_card.dart';

/// 前景内容：全部按设计稿 390×844 绝对坐标定位（FittedBox 等比缩放适配）。
class SplashBody extends StatelessWidget {
  const SplashBody({
    super.key,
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
    (FeatIcon.play, 'onboarding.featAggregate', 'splash.featAggregateSub'),
    (FeatIcon.extension, 'onboarding.featExtension', 'splash.featExtensionSub'),
    (FeatIcon.download, 'onboarding.featOffline', 'splash.featOfflineSub'),
  ];

  @override
  Widget build(BuildContext context) {
    final appTitle = FlutterI18n.translate(context, 'appTitle');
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
                        painter: IconRipplePainter(animation: pulse),
                      ),
                    ),
                  ),
                  // 图标表面斜向高光扫过（裁剪在图标圆角内）。
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(44),
                        child: CustomPaint(
                          painter: IconShinePainter(animation: pulse),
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
        Positioned(
          left: 0,
          top: 352,
          width: 390,
          height: 34,
          child: Text(
            appTitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              height: 34 / 28,
              color: AppTokens.brandDeep,
            ),
          ),
        ),
        // 标语。
        Positioned(
          left: 0,
          top: 394,
          width: 390,
          height: 15,
          child: Text(
            FlutterI18n.translate(context, 'splash.tagline'),
            textAlign: TextAlign.center,
            style: const TextStyle(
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
            child: SplashFeatureCard(
              icon: _features[i].$1,
              title: FlutterI18n.translate(context, _features[i].$2),
              subtitle: FlutterI18n.translate(context, _features[i].$3),
            ),
          ),
        // 真实进度条。
        Positioned(
          left: 85,
          top: 728,
          width: 220,
          height: 5,
          child: SplashBar(progress: progress),
        ),
        // 加载提示。
        Positioned(
          left: 0,
          top: 748,
          width: 390,
          height: 15,
          child: Text(
            FlutterI18n.translate(context, 'splash.preparing'),
            textAlign: TextAlign.center,
            style: const TextStyle(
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
                '$appTitle${version.isEmpty ? '' : ' v$version'}',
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
              painter: HaloRingPainter(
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
              painter: HaloRingPainter(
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
