import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

/// 共享底部导航：悬浮胶囊栏 + 选中底托交叉缩放（首页 / 搜索 / 我的）。
///
/// 由 [HeHeAppShell] 统一挂载（三 tab 共用单个，切换不重建），
/// 切 tab 回调走 [onSelect]（shell 转 goBranch）。
/// 切 tab 时旧槽位底托以中心横向收缩淡出，
/// 新槽位底托同时以中心横向放大淡入，图标与文字同步变色回弹。
class AppBottomNav extends StatefulWidget {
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
    double scaleX = 1,
    double opacity = 1,
  }) {
    return Positioned(
      key: key,
      left: index * slotWidth + 6,
      top: 6,
      bottom: 6,
      width: slotWidth - 12,
      child: Opacity(
        opacity: opacity,
        child: Transform.scale(
          scaleX: scaleX,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(16),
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
    final slotWidth = math.min(
      96.0,
      (MediaQuery.sizeOf(context).width - 32) / AppBottomNav._icons.length,
    );
    final pillColor = cs.primary.withValues(alpha: isDark ? 0.24 : 0.14);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Center(
        heightFactor: 1,
        child: Container(
          width: slotWidth * AppBottomNav._icons.length,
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
                      scaleX: 1 - Curves.easeInOut.transform(t),
                      opacity: 1 - Curves.easeInOut.transform(t),
                    ),
                    _indicator(
                      key: const ValueKey('bottom-nav-indicator'),
                      index: widget.currentIndex,
                      slotWidth: slotWidth,
                      color: pillColor,
                      scaleX: Curves.easeOut.transform(t),
                      opacity: Curves.easeOut.transform(t),
                    ),
                  ] else
                    _indicator(
                      key: const ValueKey('bottom-nav-indicator'),
                      index: widget.currentIndex,
                      slotWidth: slotWidth,
                      color: pillColor,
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

/// 单个导航项：图标 22 在上、标签 11 在下；整列可点。
/// 无水波纹遮挡，选中即切实心图标并快速回弹放大。
class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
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
                    size: 22,
                    color: color,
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
