import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 窗口宽度分级（Material 3 三档，与设计稿 iPad 竖/横屏的导航形态一致）：
/// compact < 600（手机）、medium 600~840（平板竖屏）、expanded >= 840（平板横屏/桌面）。
///
/// 导航形态只由**可用宽度**决定，与设备类型无关：iPad 竖屏 768 落在 medium
/// 用底部导航，横屏 1024 落在 expanded 换左侧 Rail——与「iPad首页-竖屏」
/// 「iPad首页-横屏」两帧正好对应。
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

  static double cardWidth(double availableWidth, int columns) =>
      (availableWidth - gap * (columns - 1)) / columns;
}
