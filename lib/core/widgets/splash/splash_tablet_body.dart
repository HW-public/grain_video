import 'package:flutter/foundation.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/core/widgets/splash/feat_icon.dart';
import 'package:grain_video/core/widgets/splash/halo_ring_painter.dart';
import 'package:grain_video/core/widgets/splash/splash_bar.dart';
import 'package:grain_video/core/widgets/splash/splash_body.dart';
import 'package:grain_video/core/widgets/splash/splash_feature_card.dart';

/// iPad 启动页前景（Figma 314:3609 横屏 1194×834 / 314:3610 竖屏 834×1194）：
/// 品牌胶囊 + 192 圆角图标 + 光环轨道 + 品牌名/标语 + 横排三特性卡 +
/// 底部真实进度条与版本号，全部按设计稿 1:1 画布坐标定位。
class SplashTabletBody extends StatelessWidget {
  const SplashTabletBody({
    super.key,
    required this.landscape,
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

  final bool landscape;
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
    final canvasW = landscape ? 1194.0 : 834.0;
    final logoLeft = landscape ? 501.0 : 321.0;
    final logoTop = landscape ? 142.0 : 240.0;
    final pillTop = landscape ? 92.0 : 180.0;
    final brandTop = landscape ? 354.0 : 452.0;
    final tagTop = landscape ? 416.0 : 514.0;
    final featTop = landscape ? 478.0 : 576.0;
    final featW = landscape ? 204.0 : 216.0;
    final featLefts = landscape
        ? const [271.0, 495.0, 719.0]
        : const [73.0, 309.0, 545.0];
    final trackLeft = landscape ? 487.0 : 307.0;
    final trackTop = landscape ? 702.0 : 978.0;
    final tipTop = landscape ? 720.0 : 996.0;
    final versionTop = landscape ? 770.0 : 1130.0;
    final haloLeft = logoLeft - 136;
    final haloTop = logoTop - 136;

    return Stack(
      children: [
        Positioned(
          left: (canvasW - 150) / 2,
          top: pillTop,
          width: 150,
          height: 30,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFFD5F5E7),
              borderRadius: BorderRadius.circular(15),
            ),
            alignment: Alignment.center,
            child: Text(
              FlutterI18n.translate(context, 'splash.brandPill'),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 15 / 12,
                color: AppTokens.brandDeep,
              ),
            ),
          ),
        ),
        Positioned(
          left: logoLeft,
          top: logoTop,
          width: 192,
          height: 192,
          child: buildSplashLogo(
            size: 192,
            radius: 44,
            pulse: pulse,
            press: press,
            bounce: bounce,
            onIconTapDown: onIconTapDown,
            onIconTapUp: onIconTapUp,
            onIconTap: onIconTap,
          ),
        ),
        Positioned(
          left: 0,
          top: brandTop,
          width: canvasW,
          height: 48,
          child: Text(
            appTitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 40,
              fontWeight: FontWeight.w700,
              height: 48 / 40,
              color: AppTokens.brandDeep,
            ),
          ),
        ),
        Positioned(
          left: 0,
          top: tagTop,
          width: canvasW,
          height: 19,
          child: Text(
            FlutterI18n.translate(context, 'splash.tagline'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w400,
              height: 19 / 16,
              color: AppTokens.textSecondary,
            ),
          ),
        ),
        for (var i = 0; i < _features.length; i++)
          Positioned(
            left: featLefts[i],
            top: featTop,
            width: featW,
            height: 80,
            child: SplashFeatureCard(
              icon: _features[i].$1,
              title: FlutterI18n.translate(context, _features[i].$2),
              subtitle: FlutterI18n.translate(context, _features[i].$3),
              iconLeft: 14,
              iconTop: 20,
              textLeft: 64,
              textRight: 8,
              titleTop: 18,
              subTop: 44,
              titleFontSize: 14,
              subFontSize: 11.5,
              titleLineH: 17,
              subLineH: 14,
              iconInnerSize: 22,
              borderColor: const Color(0xFFE4F1EC),
            ),
          ),
        Positioned(
          left: trackLeft,
          top: trackTop,
          width: 220,
          height: 5,
          child: SplashBar(progress: progress),
        ),
        Positioned(
          left: 0,
          top: tipTop,
          width: canvasW,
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
        Positioned(
          left: 0,
          top: versionTop,
          width: canvasW,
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
        Positioned(
          left: haloLeft,
          top: haloTop,
          width: 464,
          height: 464,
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
          left: haloLeft,
          top: haloTop,
          width: 464,
          height: 464,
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
