import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/features/home/home_layout.dart';
import 'package:grain_video/features/home/providers/home_feed_providers.dart';
import 'package:grain_video/features/home/providers/home_tab.dart';

/// 首页分类 Tab 条（推荐 / 电影 / 综艺，设计稿 4:31 / 286:4 / 286:906 / 286:540）。
///
/// 选中：品牌深绿 Semi Bold + 下划短指示条（手机 16×3、其余 18×3，圆角 1.5，
/// 居中于文字）；未选：次文字色 Medium。字号手机 15、平板/桌面 16。
/// Tab 间距按帧内 pitch 减两字宽推导：手机 28 / 平板 32 / 桌面 46（宽 ≥1200）。
/// 横向内边距随首页布局档位（见 [HomeLayout]）：手机 16 / 平板竖屏 24 /
/// 平板横屏 0（外壳胶囊已占左侧 120）/ 桌面 32。
/// 纵向：距上方轮播点 12；文字→指示条 8（手机）/ 7；指示条→网格 12。
class HomeTabBar extends ConsumerWidget {
  const HomeTabBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(homeTabProvider);
    final layout = HomeLayout.of(context);
    final phone = layout.isPhone;
    final fontSize = phone ? 15.0 : 16.0;
    final lineHeight = phone ? 18.0 : 19.0;
    final gap = phone ? 28.0 : (layout.isDesktop ? 46.0 : 32.0);
    final indicatorWidth = phone ? 16.0 : 18.0;
    final indicatorGap = phone ? 8.0 : 7.0;

    return Padding(
      padding: EdgeInsets.only(
        top: AppTokens.space3,
        left: layout.leftPadding,
        right: layout.rightPadding,
        bottom: AppTokens.space3,
      ),
      child: Row(
        children: [
          for (var i = 0; i < HomeTab.values.length; i++) ...[
            if (i > 0) SizedBox(width: gap),
            _HomeTabItem(
              tab: HomeTab.values[i],
              selected: HomeTab.values[i] == selected,
              fontSize: fontSize,
              lineHeight: lineHeight,
              indicatorWidth: indicatorWidth,
              indicatorGap: indicatorGap,
              onTap: () =>
                  ref.read(homeTabProvider.notifier).select(HomeTab.values[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _HomeTabItem extends StatelessWidget {
  const _HomeTabItem({
    required this.tab,
    required this.selected,
    required this.fontSize,
    required this.lineHeight,
    required this.indicatorWidth,
    required this.indicatorGap,
    required this.onTap,
  });

  final HomeTab tab;
  final bool selected;
  final double fontSize;
  final double lineHeight;
  final double indicatorWidth;
  final double indicatorGap;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: ValueKey('home-tab-${tab.name}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            FlutterI18n.translate(context, tab.labelKey),
            maxLines: 1,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? AppTokens.brandDeep : AppTokens.textSecondary,
              // 行高钉死（帧内文字高 18 / 19），保证文字→指示条间距精确。
              height: lineHeight / fontSize,
            ),
          ),
          SizedBox(height: indicatorGap),
          Container(
            key: ValueKey('home-tab-indicator-${tab.name}'),
            width: indicatorWidth,
            height: 3,
            decoration: BoxDecoration(
              color: selected ? AppTokens.brandDeep : Colors.transparent,
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
        ],
      ),
    );
  }
}
