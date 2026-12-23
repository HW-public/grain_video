import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/services/download_gateway.dart';
import 'package:grain_video/core/theme/tokens.dart';

/// 长剧集每组集数（用户拍板 2026-12-01：20 集，分组更小、首屏更轻）。
const episodeGroupSize = 20;

/// 当前集所在组的起始下标（0 基）；无当前集/空列表返回 0。
int episodeGroupStart(int currentIndex, int totalCount) {
  if (totalCount <= 0 || currentIndex < 0) return 0;
  final safeIndex = currentIndex >= totalCount ? totalCount - 1 : currentIndex;
  return (safeIndex ~/ episodeGroupSize) * episodeGroupSize;
}

/// 指定组的结束下标（开区间），最大不超过总集数。
int episodeGroupEnd(int groupStart, int totalCount) {
  final start = groupStart.clamp(0, totalCount);
  return (start + episodeGroupSize).clamp(start, totalCount);
}

/// 竖屏选集 4 列网格（Figma 320:13366）：圆角格，当前集浅绿描边 +
/// 左上角播放指示条，底部薄荷短条表示观看进度，右上角标表示已入队下载。
///
/// 必须走 Sliver：252 集时逐格全部构建会卡死主线程（真机抓到
/// Skipped 935 frames），SliverGrid.builder 只构建视口内的格子。
class SliverEpisodeGrid extends StatelessWidget {
  const SliverEpisodeGrid({
    super.key,
    required this.package,
    required this.titles,
    required this.urls,
    required this.onTap,
    required this.progressOf,
    this.currentIndex = -1,
    this.currentCellKey,
  });

  /// 当前插件包名（查询单集下载状态用）。
  final String package;

  /// 当前格定位锚点；配合外层 ensureVisible 自动滚到当前集。
  final GlobalKey? currentCellKey;

  /// 与 [urls] 等长；标题为空时回退显示两位集数（01、02…）。
  final List<String> titles;
  final List<String> urls;

  /// 当前集下标（0 基）；-1 表示无高亮。
  final int currentIndex;

  final ValueChanged<int> onTap;

  /// 第 i 集的观看进度（0~1，无记录返回 0）。
  final double Function(int index) progressOf;

  /// 格子高度：长文案（如综艺日期+期名）可换两行完整展示。
  static const double cellHeight = 48;
  static const double cellSpacing = 10;
  static const double rowStride = cellHeight + cellSpacing;

  static String episodeLabel(String title, int index) {
    final t = title.trim();
    if (t.isEmpty) return '${index + 1}'.padLeft(2, '0');
    final n = int.tryParse(t);
    return n != null ? '$n'.padLeft(2, '0') : t;
  }

  @override
  Widget build(BuildContext context) {
    return SliverGrid.builder(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: cellSpacing,
        crossAxisSpacing: 10,
        mainAxisExtent: cellHeight,
      ),
      itemCount: urls.length,
      itemBuilder: (context, i) {
        return _EpisodeCell(
          key: i == currentIndex ? currentCellKey : null,
          label: episodeLabel(i < titles.length ? titles[i] : '', i),
          selected: i == currentIndex,
          progress: progressOf(i),
          onTap: () => onTap(i),
          epUrl: urls[i],
          package: package,
        );
      },
    );
  }
}

class _EpisodeCell extends StatelessWidget {
  const _EpisodeCell({
    super.key,
    required this.label,
    required this.selected,
    required this.progress,
    required this.onTap,
    required this.epUrl,
    required this.package,
  });

  final String label;
  final bool selected;
  final double progress;
  final VoidCallback onTap;
  final String epUrl;
  final String package;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: DownloadGateway.version,
      builder: (context, _, _) {
        final downloaded =
            DownloadGateway.isEnqueued?.call(package, epUrl) ?? false;
        final watched = progress > 0.001;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Container(
              decoration: BoxDecoration(
                color: selected
                    ? AppTokens.playerMintSoft
                    : AppTokens.playerCellBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected ? AppTokens.brandDeep : AppTokens.playerLine,
                  width: selected ? 1.5 : 1,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(5, 6, 5, 8),
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: label.length > 6
                            ? 11
                            : (selected ? 13.5 : 13),
                        height: 1.15,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: selected
                            ? AppTokens.brandDeep
                            : AppTokens.textSecondary,
                      ),
                    ),
                  ),
                  if (watched)
                    Positioned(
                      bottom: 5,
                      child: Container(
                        width: 16,
                        height: 2.5,
                        decoration: BoxDecoration(
                          color: AppTokens.mint.primary,
                          borderRadius: BorderRadius.circular(1.25),
                        ),
                      ),
                    ),
                  if (selected)
                    const Positioned(
                      top: 4,
                      left: 5,
                      child: _PlayingBarsIcon(size: 10),
                    ),
                  if (downloaded)
                    const Positioned(
                      top: 4,
                      right: 5,
                      child: Icon(
                        Icons.download_outlined,
                        size: 10,
                        color: AppTokens.brandDeep,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 当前集左上角三根高低错落的播放指示条（Figma 320:13444）。
class _PlayingBarsIcon extends StatelessWidget {
  const _PlayingBarsIcon({this.size = 12});

  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _PlayingBarsPainter(color: AppTokens.brandDeep),
    );
  }
}

class _PlayingBarsPainter extends CustomPainter {
  const _PlayingBarsPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    const heights = [0.55, 0.95, 0.45];
    for (var i = 0; i < 3; i++) {
      final x = 1.6 + i * 4.2;
      final h = size.height * heights[i];
      canvas.drawLine(
        Offset(x, (size.height - h) / 2),
        Offset(x, (size.height + h) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_PlayingBarsPainter oldDelegate) =>
      oldDelegate.color != color;
}
