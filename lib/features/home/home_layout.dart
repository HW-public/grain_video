import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/layout/breakpoints.dart';

/// 首页响应式尺寸（对应设计稿四端帧：手机 4:31 / iPad 竖屏 286:4 /
/// iPad 横屏 286:906 / 桌面 286:540）：横向内边距、网格间距、hero 卡高与
/// 字号、轮播点间距。
///
/// 平板横屏与桌面由外壳在左侧挂了导航（悬浮胶囊 120 / 展开侧栏 208），
/// 内容区已整体右移，因此左侧内边距不再叠加帧内 x=120/240 的基准。
class HomeLayout {
  const HomeLayout._({
    required this.isPhone,
    required this.isDesktop,
    required this.leftPadding,
    required this.rightPadding,
    required this.gridGap,
    required this.heroHeight,
    required this.heroInnerPad,
    required this.heroChipSize,
    required this.heroTitleSize,
    required this.heroSubSize,
    required this.heroPlaySize,
    required this.heroPlayIconSize,
    required this.heroEmptyTitleSize,
    required this.heroEmptyHintSize,
  });

  factory HomeLayout.of(BuildContext context) =>
      HomeLayout.fromSize(MediaQuery.sizeOf(context));

  factory HomeLayout.fromSize(Size size) {
    if (Breakpoints.isHandset(size)) {
      return const HomeLayout._(
        isPhone: true,
        isDesktop: false,
        leftPadding: 16,
        rightPadding: 16,
        gridGap: 10,
        heroHeight: 168,
        heroInnerPad: 12,
        heroChipSize: 10,
        heroTitleSize: 16,
        heroSubSize: 11,
        heroPlaySize: 32,
        heroPlayIconSize: 18,
        heroEmptyTitleSize: 15,
        heroEmptyHintSize: 12,
      );
    }
    if (size.width >= desktopMinWidth) {
      return const HomeLayout._(
        isPhone: false,
        isDesktop: true,
        leftPadding: 32,
        rightPadding: 32,
        gridGap: 16,
        heroHeight: 320,
        heroInnerPad: 24,
        heroChipSize: 13,
        heroTitleSize: 34,
        heroSubSize: 15,
        heroPlaySize: 64,
        heroPlayIconSize: 32,
        heroEmptyTitleSize: 24,
        heroEmptyHintSize: 16,
      );
    }
    if (Breakpoints.usesSideNav(size)) {
      // iPad 横屏：外壳已把内容整体放在悬浮胶囊右侧（x=120 起）。
      return const HomeLayout._(
        isPhone: false,
        isDesktop: false,
        leftPadding: 0,
        rightPadding: 24,
        gridGap: 13,
        heroHeight: 168,
        heroInnerPad: 12,
        heroChipSize: 11,
        heroTitleSize: 20,
        heroSubSize: 12,
        heroPlaySize: 52,
        heroPlayIconSize: 26,
        heroEmptyTitleSize: 18,
        heroEmptyHintSize: 14,
      );
    }
    return const HomeLayout._(
      isPhone: false,
      isDesktop: false,
      leftPadding: 24,
      rightPadding: 24,
      gridGap: 12,
      heroHeight: 184,
      heroInnerPad: 16,
      heroChipSize: 11,
      heroTitleSize: 20,
      heroSubSize: 12,
      heroPlaySize: 52,
      heroPlayIconSize: 26,
      heroEmptyTitleSize: 18,
      heroEmptyHintSize: 14,
    );
  }

  /// 桌面级宽屏阈值（与外壳 `AppSideRail.brandTextMinWidth` 一致）。
  static const double desktopMinWidth = 1200;

  final bool isPhone;
  final bool isDesktop;
  final double leftPadding;
  final double rightPadding;
  final double gridGap;
  final double heroHeight;
  final double heroInnerPad;
  final double heroChipSize;
  final double heroTitleSize;
  final double heroSubSize;
  final double heroPlaySize;
  final double heroPlayIconSize;
  final double heroEmptyTitleSize;
  final double heroEmptyHintSize;

  EdgeInsets get horizontalPadding =>
      EdgeInsets.only(left: leftPadding, right: rightPadding);

  EdgeInsets get gridPadding =>
      EdgeInsets.fromLTRB(leftPadding, 0, rightPadding, 9);
}
