import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 窗口宽度分级（Material 3 三档，与设计稿 iPad 竖/横屏的导航形态一致）：
/// compact < 600（手机）、medium 600~840（平板竖屏）、expanded >= 840（平板横屏/桌面）。
///
/// 导航形态由宽度与是否手机共同决定（[Breakpoints.usesSideNav]）：平板竖屏
/// 窄于 840 用底部导航，平板横屏 ≥840 换左侧 Rail，手机横屏即使宽 ≥840 仍用底导。
enum WindowSizeClass { compact, medium, expanded }

abstract final class Breakpoints {
  static const double mediumMin = 600;
  static const double expandedMin = 840;

  static WindowSizeClass fromWidth(double width) {
    if (width >= expandedMin) return WindowSizeClass.expanded;
    if (width >= mediumMin) return WindowSizeClass.medium;
    return WindowSizeClass.compact;
  }

  static WindowSizeClass of(BuildContext context) =>
      fromWidth(MediaQuery.sizeOf(context).width);

  /// 是否手机（短边 < 600dp）：最短边与旋转方向无关，手机横屏 844×390
  /// 仍判手机、平板竖屏 768×1024 判平板。用于方向锁定等「设备形态」判断，
  /// 与只看宽度的 [fromWidth]（导航形态）区分。
  static bool isHandset(Size size) => size.shortestSide < mediumMin;

  /// 外壳是否使用左侧导航（悬浮胶囊 / 侧栏 Rail）：宽 ≥840 且非手机短边。
  /// 手机横屏（如 844×390 / 915×412）宽虽 ≥840，但短边 <600 仍用手机底导。
  static bool usesSideNav(Size size) =>
      !isHandset(size) && fromWidth(size.width) == WindowSizeClass.expanded;
}

/// 海报瀑布流的列宽策略：按目标卡宽算列数，窄屏保底 2 列。
///
/// 390→2 列、768→4 列、1024（减 Rail）→5 列、1440（减 Rail）→6 列，
/// 与设计稿桌面首页「每分类行 6 张卡」一致。
/// 卡宽必须与列数同源算出（[BangumiCard] 的封面高度由卡宽推），
/// 否则瀑布流实际列宽与卡片内预算不一致会错位。
abstract final class PosterGrid {
  /// 列间距（设计稿 10）。
  static const double gap = 10;

  /// 目标卡宽：决定同等宽度下能塞几列。
  static const double targetCardWidth = 180;

  static int columns(double availableWidth) =>
      math.max(2, (availableWidth / targetCardWidth).floor());

  static double cardWidth(
    double availableWidth,
    int columns, {
    double gap = PosterGrid.gap,
  }) => (availableWidth - gap * (columns - 1)) / columns;
}
