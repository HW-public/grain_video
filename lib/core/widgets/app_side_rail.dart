import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import 'package:grain_video/core/theme/tokens.dart';

/// Rail 上「我的」里的快捷入口（用户拍板 2026-12-14）：宽屏 Rail 比底导宽裕，
/// 把扩展管理、追番列表提到一级；竖屏底导仍保持 首页/搜索/我的 三项。
class AppRailShortcut {
  const AppRailShortcut({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// 左侧一级导航（平板横屏 / 桌面，设计稿「iPad首页-横屏」`rail` 与
/// 「桌面首页」`rail-bg` 同构）：顶部品牌标 + 纵向导航项，右侧一条分隔线。
///
/// 导航形态只由窗口宽度决定（见 [Breakpoints]），不是「平板用 Rail、
/// 手机用底导」的设备判断——iPad 竖屏 768 仍是底导，横屏 1024 才换 Rail。
class AppSideRail extends StatelessWidget {
  const AppSideRail({
    super.key,
    required this.currentIndex,
    required this.onSelect,
    this.showBrandText = false,
    this.shortcuts = const [],
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  /// 插在「搜索」与「我的」之间的快捷入口。
  final List<AppRailShortcut> shortcuts;

  /// 品牌标右侧是否显示 App 名与副标题：桌面帧有（`rail-name`/`rail-sub`），
  /// 平板帧只有 logo。
  final bool showBrandText;

  /// 栏宽：扩展态（图标 + 文字）与紧凑态（仅图标）。
  static const double extendedWidth = 208;
  static const double compactWidth = 80;

  /// 展开品牌文字所需的最小窗口宽度（设计稿桌面帧 1440；
  /// 平板横屏 1024~1199 保持紧凑 Rail）。
  static const double brandTextMinWidth = 1200;

  static const _icons = [
    Icons.home_outlined,
    Icons.search,
    Icons.person_outline,
  ];
  static const _labelKeys = ['nav.home', 'nav.search', 'nav.me'];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final extended = showBrandText;
    final width = extended ? extendedWidth : compactWidth;
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: AppTokens.surface,
        border: Border(
          right: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: SafeArea(
        // 白底铺到窗口边缘，只让内容避开状态栏与底部手势条。
        right: false,
        child: Column(
          crossAxisAlignment: extended
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                extended ? AppTokens.space4 : 0,
                AppTokens.space4,
                extended ? AppTokens.space4 : 0,
                AppTokens.space3,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.play_circle_fill_rounded,
                      size: 22,
                      color: cs.primary,
                    ),
                  ),
                  if (extended) ...[
                    const SizedBox(width: AppTokens.space2),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            FlutterI18n.translate(context, 'appTitle'),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppTokens.textPrimary,
                              height: 1.2,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            FlutterI18n.translate(context, 'appTagline'),
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTokens.textTertiary,
                              height: 1.4,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Divider(height: 1, color: Theme.of(context).dividerColor),
            const SizedBox(height: AppTokens.space2),
            for (var i = 0; i < _icons.length; i++) ...[
              _RailItem(
                icon: _icons[i],
                label: FlutterI18n.translate(context, _labelKeys[i]),
                selected: i == currentIndex,
                extended: extended,
                onTap: () => onSelect(i),
              ),
              // 快捷入口插在「搜索」之后（下标 1）。
              if (i == 1)
                for (final shortcut in shortcuts)
                  _RailItem(
                    icon: shortcut.icon,
                    label: shortcut.label,
                    selected: false,
                    extended: extended,
                    onTap: shortcut.onTap,
                  ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 单个 Rail 导航项：横向（图标 + 文字）或纵向（仅图标）两种形态。
class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.extended,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool extended;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = selected ? cs.primary : AppTokens.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.space2,
        vertical: 2,
      ),
      child: Material(
        color: selected ? cs.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(AppTokens.radiusCard),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTokens.radiusCard),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: extended ? AppTokens.space3 : 0,
              vertical: 10,
            ),
            child: extended
                ? Row(
                    children: [
                      Icon(icon, size: 20, color: color),
                      const SizedBox(width: AppTokens.space3),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: selected ? AppTokens.textPrimary : color,
                        ),
                      ),
                    ],
                  )
                : SizedBox(
                    width: 48,
                    child: Column(
                      children: [
                        Icon(icon, size: 20, color: color),
                        const SizedBox(height: 4),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: selected ? AppTokens.textPrimary : color,
                          ),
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
