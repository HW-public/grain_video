import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';

/// 设置-外观页主题色卡（Figma 320:11303，112×156）：
/// 顶部 24 高主题色条 + 两条骨架线 + 居中 28 色点 + 主题名与描述；
/// 选中态 2px 品牌绿描边 + 右上 22×22 对勾圆标。
class ThemePreviewCard extends StatelessWidget {
  const ThemePreviewCard({
    super.key,
    required this.palette,
    required this.name,
    required this.description,
    this.selected = false,
    this.onTap,
  });

  final AppPalette palette;
  final String name;
  final String description;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 156,
          child: Stack(
            children: [
              Positioned(
                left: 10,
                right: 10,
                top: 10,
                height: 24,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.primary,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const Positioned(
                left: 12,
                top: 42,
                width: 68,
                height: 6,
                child: ColoredBox(color: AppTokens.wireTrack),
              ),
              const Positioned(
                left: 12,
                top: 53,
                width: 48,
                height: 6,
                child: ColoredBox(color: AppTokens.wireTrack),
              ),
              Positioned(
                top: 64,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: palette.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 10,
                right: 6,
                top: 102,
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 15 / 12.5,
                    fontWeight: FontWeight.w600,
                    color: selected
                        ? AppTokens.brandDeep
                        : AppTokens.textPrimary,
                  ),
                ),
              ),
              Positioned(
                left: 10,
                right: 6,
                top: 123,
                child: Text(
                  description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    height: 12 / 10,
                    color: AppTokens.textTertiary,
                  ),
                ),
              ),
              if (selected)
                const Positioned(top: 8, right: 6, child: SelectedCheckBadge()),
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppTokens.radiusCard),
                      border: Border.all(
                        color: selected
                            ? AppTokens.brandDeep
                            : AppTokens.divider,
                        width: selected ? 2 : 1,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 外观页选中卡右上角 22×22 对勾圆标（Figma 320:11308）。
class SelectedCheckBadge extends StatelessWidget {
  const SelectedCheckBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      padding: const EdgeInsets.all(1.5),
      decoration: const BoxDecoration(
        color: AppTokens.surface,
        shape: BoxShape.circle,
      ),
      child: const DecoratedBox(
        decoration: BoxDecoration(
          color: AppTokens.brandDeep,
          shape: BoxShape.circle,
        ),
        child: Icon(Icons.check, size: 12, color: AppTokens.surface),
      ),
    );
  }
}
