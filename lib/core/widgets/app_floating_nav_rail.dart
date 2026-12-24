import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

/// 平板横屏悬浮胶囊导航（Figma 428:232 / 428:270 `左侧导航`）：
/// 88×368 rx28 白底 + 投影，浮在页面左上角；顶部 40×40 品牌标，
/// 下方「首页 / 搜索 / 扩展 / 我的」4 项（64×60 槽位，步距 68），
/// 选中底托 64×60 rx16 主色 14% 透明。扩展是压栈二级页入口，不对应分支下标。
/// 切换动画与 [AppBottomNav] 一致：旧底托收缩淡出、新底托放大淡入（200ms，
/// 沿竖栏轴向取 scaleY），图标/文字变色回弹（180ms easeOutBack），无水波纹。
class AppFloatingNavRail extends StatefulWidget {
  const AppFloatingNavRail({
    super.key,
    required this.currentIndex,
    required this.onSelect,
    required this.onExtensions,
  });

  /// 当前分支下标（0 首页 / 1 搜索 / 2 我的）。
  final int currentIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onExtensions;

  static const double railWidth = 88;
  static const double railHeight = 368;

  /// 内容区左侧预留宽度：左距 16 + 胶囊 88 + 间距 16（设计稿内容基准 x=120）。
  static const double reservedWidth = 120;

  /// 分支下标 → 胶囊槽位（0 首页 / 1 搜索 / 2 扩展 / 3 我的）。
  static int slotForBranch(int branchIndex) => switch (branchIndex) {
    0 => 0,
    1 => 1,
    _ => 3,
  };

  @override
  State<AppFloatingNavRail> createState() => _AppFloatingNavRailState();
}

class _AppFloatingNavRailState extends State<AppFloatingNavRail>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  late int _previousBranch = widget.currentIndex;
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
  void didUpdateWidget(AppFloatingNavRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      _previousBranch = oldWidget.currentIndex;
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
    required int slot,
    double scaleY = 1,
    double opacity = 1,
  }) {
    final cs = Theme.of(context).colorScheme;
    final isDark = cs.brightness == Brightness.dark;
    return Positioned(
      left: 12,
      top: 84.0 + 68 * slot,
      width: 64,
      height: 60,
      child: IgnorePointer(
        child: Opacity(
          key: key,
          opacity: opacity,
          child: Transform.scale(
            scaleY: scaleY,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: isDark ? 0.24 : 0.14),
                borderRadius: BorderRadius.circular(16),
              ),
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
    const labelKeys = ['nav.home', 'nav.search', 'nav.extensions', 'nav.me'];
    const icons = [
      Icons.home_outlined,
      Icons.search,
      Icons.extension_outlined,
      Icons.person_outline_rounded,
    ];
    const selectedIcons = [
      Icons.home_rounded,
      Icons.search_rounded,
      Icons.extension_rounded,
      Icons.person_rounded,
    ];
    return Container(
      width: AppFloatingNavRail.railWidth,
      height: AppFloatingNavRail.railHeight,
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            left: 24,
            top: 20,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.play_circle_fill_rounded,
                size: 22,
                color: cs.primary,
              ),
            ),
          ),
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value;
              final selectedSlot = AppFloatingNavRail.slotForBranch(
                widget.currentIndex,
              );
              if (_animating && _previousBranch != widget.currentIndex) {
                final outgoingSlot = AppFloatingNavRail.slotForBranch(
                  _previousBranch,
                );
                return Stack(
                  children: [
                    _indicator(
                      key: const ValueKey('floating-nav-indicator-outgoing'),
                      slot: outgoingSlot,
                      scaleY: 1 - Curves.easeInOut.transform(t),
                      opacity: 1 - Curves.easeInOut.transform(t),
                    ),
                    _indicator(
                      key: const ValueKey('floating-nav-indicator'),
                      slot: selectedSlot,
                      scaleY: Curves.easeOut.transform(t),
                      opacity: Curves.easeOut.transform(t),
                    ),
                  ],
                );
              }
              return Stack(
                children: [
                  _indicator(
                    key: const ValueKey('floating-nav-indicator'),
                    slot: selectedSlot,
                  ),
                ],
              );
            },
          ),
          for (var i = 0; i < 4; i++)
            Positioned(
              left: 12,
              top: 84.0 + 68 * i,
              width: 64,
              height: 60,
              child: _SlotItem(
                icon: icons[i],
                selectedIcon: selectedIcons[i],
                label: FlutterI18n.translate(context, labelKeys[i]),
                selected:
                    i == AppFloatingNavRail.slotForBranch(widget.currentIndex),
                onTap: () {
                  if (i == 2) {
                    widget.onExtensions();
                  } else {
                    widget.onSelect(i == 3 ? 2 : i);
                  }
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// 单个胶囊项：与底导 `_NavItem` 同一套变色回弹参数。
class _SlotItem extends StatelessWidget {
  const _SlotItem({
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
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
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
