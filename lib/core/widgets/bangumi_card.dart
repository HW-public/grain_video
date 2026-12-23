import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/adaptive_cover.dart';
import 'package:grain_video/core/widgets/cover_ratio.dart';
import 'package:grain_video/core/widgets/hero_cover.dart';

/// 共享封面卡片（设计稿卡片范式，用户拍板 2026-12-01：网格随海报比例变化）：
/// 封面高度 = 卡宽 ÷ 图片真实宽高比（竖海报高、横海报矮），标题 + update 角标。
///
/// 比例经 [CoverRatio] 解析（全 App 按 URL 缓存）；未解析前按 2:3 竖海报
/// 占位，解析完成即重建。极端比例钳制到 [CoverRatio.minRatio, maxRatio]，
/// 超出部分由 [AdaptiveCover] 的模糊铺底兜底。
class BangumiCard extends StatefulWidget {
  const BangumiCard({
    super.key,
    required this.coverUrl,
    required this.title,
    this.update = '',
    this.subtitle = '',
    this.progress,
    this.width = 160,
    this.heroTag = '',
    this.onTap,
  });

  /// 共享元素 tag（非空时封面参与 Hero 飞入播放页）。
  final String heroTag;

  /// 封面图地址；为空或加载失败时显示占位。
  final String coverUrl;

  /// 卡片标题（单行截断）。
  final String title;

  /// 角标文案（「第 12 集」「更至 28」）；为空则不显示。
  final String update;

  /// 标题下方副文案（「樱花源 · 3 天前」）；为空则不显示。
  final String subtitle;

  /// 0~1 播放进度；非空时在封面底缘内嵌进度条。
  final double? progress;

  /// 卡片总宽；封面高度由图片比例推出。
  final double width;

  final VoidCallback? onTap;

  /// 封面比例未解析前的回退值（竖海报为主，先按 2:3 占位减少跳动）。
  static const double fallbackCoverRatio = AppTokens.coverRatioComic;

  /// 角标底 `rgba(22,36,31,.72)`（设计稿角标底 #16241F 72%）。
  static const Color badgeBackground = Color(0xB816241F);

  /// 卡片在给定宽度与封面比例下的总高（骨架屏/自绘网格预算用）——
  /// 与 build 内部布局严格同源：封面 + 间距6 + 标题行18 +（副标间距2 + 副标行15）。
  /// 文本排版会把行高**向上取整**到整数像素（实测 21.6→22），预算同步 ceil。
  static double gridHeight(
    double width,
    TextScaler scaler, {
    bool hasSubtitle = true,
    double coverRatio = fallbackCoverRatio,
  }) {
    return width / coverRatio +
        (AppTokens.space1 + 2) +
        scaler.scale(18).ceilToDouble() +
        (hasSubtitle ? 2 + scaler.scale(15).ceilToDouble() : 0);
  }

  @override
  State<BangumiCard> createState() => _BangumiCardState();
}

class _BangumiCardState extends State<BangumiCard> {
  double? _coverRatio;

  @override
  void initState() {
    super.initState();
    _loadRatio();
  }

  @override
  void didUpdateWidget(BangumiCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverUrl != widget.coverUrl) {
      _loadRatio();
    }
  }

  void _loadRatio() {
    _coverRatio = CoverRatio.of(widget.coverUrl);
    CoverRatio.resolve(widget.coverUrl, (ratio) {
      if (!mounted) return;
      setState(() => _coverRatio = ratio);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ratio = CoverRatio.clamp(
      _coverRatio ?? BangumiCard.fallbackCoverRatio,
    );
    final coverHeight = widget.width / ratio;
    return SizedBox(
      width: widget.width,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(AppTokens.radiusCard),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _Cover(
              coverUrl: widget.coverUrl,
              update: widget.update,
              progress: widget.progress,
              width: widget.width,
              height: coverHeight,
              heroTag: widget.heroTag,
            ),
            const SizedBox(height: AppTokens.space1 + 2),
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
                // 行高钉死 18px（×textScaler）：CJK 字体自然行高比 Roboto 大，
                // 不定高会让网格卡高预算在不同字体/字号下溢出（真机抓包 4px）。
                height: 18 / 13,
              ),
            ),
            if (widget.subtitle.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                widget.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  // 帧 21:19/4:31 副标规格 11/400；行高钉死 15px（同标题理由）。
                  fontSize: 11,
                  color: cs.onSurface.withValues(alpha: 0.45),
                  height: 15 / 11,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({
    required this.coverUrl,
    required this.update,
    required this.progress,
    required this.width,
    required this.height,
    required this.heroTag,
  });

  final String coverUrl;
  final String update;
  final double? progress;
  final double width;
  final double height;
  final String heroTag;

  @override
  Widget build(BuildContext context) {
    final clampedProgress = progress?.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (coverUrl.isEmpty)
              const _CoverPlaceholder()
            else
              HeroCover(
                tag: heroTag,
                child: AdaptiveCover(
                  url: coverUrl,
                  width: width,
                  height: height,
                ),
              ),
            if (update.isNotEmpty)
              Positioned(
                top: 6,
                right: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: BangumiCard.badgeBackground,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    update,
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            if (clampedProgress != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  height: 3,
                  color: const Color(0x59FFFFFF),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: clampedProgress,
                      child: ColoredBox(
                        // 进度填充 = 主色强调，跟随主题（亮=primary / 暗=primarySoft）。
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 封面占位：弱表面底 + 描边图标（与卡片表面区分）。
class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ColoredBox(
      color: cs.onSurface.withValues(alpha: 0.05),
      child: Center(
        child: Icon(
          Icons.image_outlined,
          size: 32,
          color: cs.onSurface.withValues(alpha: 0.45),
        ),
      ),
    );
  }
}
