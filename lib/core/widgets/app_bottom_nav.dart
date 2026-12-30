import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import 'package:grain_video/core/layout/breakpoints.dart';

/// 共享底部导航：悬浮胶囊栏 + 选中底托交叉缩放（首页 / 搜索 / 我的）。
///
/// 由 [HeHeAppShell] 统一挂载（三 tab 共用单个，切换不重建），
/// 切 tab 回调走 [onSelect]（shell 转 goBranch）。
/// 切 tab 时旧槽位底托以中心横向收缩淡出，
/// 新槽位底托同时以中心横向放大淡入，图标与文字同步变色回弹。
///
/// 尺寸按设计稿分两档：手机 288×64（槽宽 96、底托 84×52 rx16、图标 22、文字 11）；
/// 平板竖屏 480×72（槽宽 160、底托 148×56 rx18、图标 24、文字 12，见 428:143）。
class AppBottomNav extends StatefulWidget {
  const AppBottomNav({
    super.key,
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  /// 手机栏高 64 + 底部悬浮间距 8：页面开启 extendBody 时用于预留底部滚动空间。
  static const totalHeight = 72.0;

  /// 平板竖屏栏高 72 + 底部悬浮间距 8。
  static const tabletTotalHeight = 80.0;

  /// 当前窗口需要为底导预留的底部滚动空间；左侧导航形态没有底导，返回 0。
  static double reserveHeight(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (Breakpoints.usesSideNav(size)) return 0;
    return Breakpoints.isHandset(size) ? totalHeight : tabletTotalHeight;
  }

  static const _icons = [
    Icons.home_outlined,
    Icons.search,
    Icons.person_outline_rounded,
  ];
  static const _selectedIcons = [
    Icons.home_rounded,
    Icons.search_rounded,
    Icons.person_rounded,
  ];
  static const _labelKeys = ['nav.home', 'nav.search', 'nav.me'];

  @override
  State<AppBottomNav> createState() => _AppBottomNavState();
}

class _AppBottomNavState extends State<AppBottomNav>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  late int _previousIndex = widget.currentIndex;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _animating = false);
      }
    });
  }

  @override
  void didUpdateWidget(AppBottomNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      _previousIndex = oldWidget.currentIndex;
      _animating = true;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _indicator({
    Key? key,
    required int index,
    required double slotWidth,
    required Color color,
    required double radius,
    required double inset,
    double scaleX = 1,
    double opacity = 1,
  }) {
    return Positioned(
      key: key,
      left: index * slotWidth + 6,
      top: inset,
      bottom: inset,
      width: slotWidth - 12,
      child: Opacity(
        opacity: opacity,
        child: Transform.scale(
          scaleX: scaleX,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(radius),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = cs.brightness == Brightness.dark;
    final tablet = !Breakpoints.isHandset(MediaQuery.sizeOf(context));
    // 手机 288×64（槽宽 96）→ 平板竖屏 480×72（槽宽 160，见 428:143）。
    final barHeight = tablet ? 72.0 : 64.0;
    final maxSlotWidth = tablet ? 160.0 : 96.0;
    final indicatorRadius = tablet ? 18.0 : 16.0;
    final indicatorInset = tablet ? 8.0 : 6.0;
    final iconSize = tablet ? 24.0 : 22.0;
    final labelSize = tablet ? 12.0 : 11.0;
    final slotWidth = math.min(
      maxSlotWidth,
      (MediaQuery.sizeOf(context).width - 32) / AppBottomNav._icons.length,
    );
    final pillColor = cs.primary.withValues(alpha: isDark ? 0.24 : 0.14);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Center(
        heightFactor: 1,
        child: Container(
          width: slotWidth * AppBottomNav._icons.length,
          height: barHeight,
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
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value;
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (_animating && _previousIndex != widget.currentIndex) ...[
                    _indicator(
                      key: const ValueKey('bottom-nav-indicator-outgoing'),
                      index: _previousIndex,
                      slotWidth: slotWidth,
                      color: pillColor,
                      radius: indicatorRadius,
                      inset: indicatorInset,
                      scaleX: 1 - Curves.easeInOut.transform(t),
                      opacity: 1 - Curves.easeInOut.transform(t),
                    ),
                    _indicator(
                      key: const ValueKey('bottom-nav-indicator'),
                      index: widget.currentIndex,
                      slotWidth: slotWidth,
                      color: pillColor,
                      radius: indicatorRadius,
                      inset: indicatorInset,
                      scaleX: Curves.easeOut.transform(t),
                      opacity: Curves.easeOut.transform(t),
                    ),
                  ] else
                    _indicator(
                      key: const ValueKey('bottom-nav-indicator'),
                      index: widget.currentIndex,
                      slotWidth: slotWidth,
                      color: pillColor,
                      radius: indicatorRadius,
                      inset: indicatorInset,
                    ),
                  Row(
                    children: [
                      for (var i = 0; i < AppBottomNav._icons.length; i++)
                        SizedBox(
                          width: slotWidth,
                          child: _NavItem(
                            icon: AppBottomNav._icons[i],
                            selectedIcon: AppBottomNav._selectedIcons[i],
                            label: FlutterI18n.translate(
                              context,
                              AppBottomNav._labelKeys[i],
                            ),
                            selected: i == widget.currentIndex,
                            iconSize: iconSize,
                            labelSize: labelSize,
                            onTap: () => widget.onSelect(i),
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

/// 单个导航项：图标在上、标签在下；整列可点。
/// 无水波纹遮挡，选中即切实心图标并快速回弹放大。
class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.iconSize,
    required this.labelSize,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final double iconSize;
  final double labelSize;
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
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: selected ? 1 : 0),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutBack,
          builder: (context, t, _) {
            // easeOutBack 会过冲 >1，颜色插值须夹在 [0,1] 内。
            final colorT = t.clamp(0.0, 1.0);
            final color = Color.lerp(idle, cs.primary, colorT);
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Transform.scale(
                  scale: selected ? 0.88 + 0.12 * t : 1.0,
                  child: Icon(
                    selected ? selectedIcon : icon,
                    size: iconSize,
                    color: color,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: labelSize,
                    height: 1.1,
                    fontWeight: FontWeight.lerp(
                      FontWeight.w400,
                      FontWeight.w600,
                      colorT,
                    ),
                    color: color,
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
