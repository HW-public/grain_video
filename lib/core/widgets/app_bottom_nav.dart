import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 共享底部导航：悬浮胶囊栏 + 滑动选中底托（首页 / 搜索 / 我的）。
///
/// 由 [HeHeAppShell] 统一挂载（三 tab 共用单个，切换不重建），
/// 切 tab 回调走 [onSelect]（shell 转 goBranch）。
/// 选中底托随 [currentIndex] 在槽位间滑动，图标与文字同步变色回弹。
class AppBottomNav extends StatelessWidget {
  const AppBottomNav({
    super.key,
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  /// 栏高 64 + 底部悬浮间距 8：页面开启 extendBody 时用于预留底部滚动空间。
  static const totalHeight = 72.0;

  static const _icons = [
    Icons.home_outlined,
    Icons.search,
    Icons.person_outline,
  ];
  static const _labels = ['首页', '搜索', '我的'];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = cs.brightness == Brightness.dark;
    final slotWidth = math.min(
      96.0,
      (MediaQuery.sizeOf(context).width - 32) / _icons.length,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Center(
        heightFactor: 1,
        child: Container(
          width: slotWidth * _icons.length,
          height: 64,
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.08),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: currentIndex.toDouble()),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOutCubic,
            builder: (context, index, _) {
              return Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(
                    key: const ValueKey('bottom-nav-indicator'),
                    left: index * slotWidth + 6,
                    top: 6,
                    bottom: 6,
                    width: slotWidth - 12,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: cs.primary.withValues(
                          alpha: isDark ? 0.24 : 0.14,
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < _icons.length; i++)
                        SizedBox(
                          width: slotWidth,
                          child: _NavItem(
                            icon: _icons[i],
                            label: _labels[i],
                            selected: i == currentIndex,
                            onTap: () => onSelect(i),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 单个导航项：图标 22 在上、标签 11 在下；整列可点，选中时图标轻微回弹放大。
class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final idle = cs.onSurface.withValues(alpha: 0.72);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: selected ? 1 : 0),
          duration: Duration(milliseconds: selected ? 300 : 180),
          curve: selected ? Curves.easeOutBack : Curves.easeIn,
          builder: (context, t, _) {
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Transform.scale(
                  scale: 1 + 0.1 * t,
                  child: Icon(
                    icon,
                    size: 22,
                    color: Color.lerp(idle, cs.primary, t),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.1,
                    fontWeight: FontWeight.lerp(
                      FontWeight.w400,
                      FontWeight.w600,
                      t,
                    ),
                    color: Color.lerp(idle, cs.primary, t),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
