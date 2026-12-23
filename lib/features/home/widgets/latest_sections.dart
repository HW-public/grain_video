import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/nav/push_guard.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/widgets/bangumi_card.dart';
import 'package:grain_video/core/widgets/sliver_poster_grid.dart';
import 'package:grain_video/core/widgets/skeleton_bangumi_grid.dart';
import 'package:grain_video/features/home/providers/home_providers.dart';
import 'package:grain_video/features/home/widgets/section_header.dart';
import 'package:grain_video/features/home/widgets/section_error.dart';
import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/constants/hero_tags.dart';
import 'package:grain_video/core/constants/route_queries.dart';

/// 单个扩展的「扩展名 · 最近更新」分区（首页 sliver，K-08）。
///
/// 每个源各自走 [pluginLatestProvider]，加载互不阻塞、失败互不牵连——
/// 慢源不再拖住首屏，装了几个扩展首页就出现几个分区。每源只拉第一页
/// （懒加载，不做无限翻页）；封面按图片真实宽高比自适配（竖海报高、
/// 横海报矮，见 [BangumiCard]），不为统一比例裁切横屏海报。
///
/// 本组件是 **sliver**（须放在 [CustomScrollView] 的 slivers 里）：
/// 分区内的瀑布流只在本区进入视口时才构建/布局，不再是「N 源 × 12 卡」
/// 同帧全量布局。
class SourceLatestSection extends ConsumerWidget {
  const SourceLatestSection({
    super.key,
    required this.package,
    required this.name,
  });

  /// 插件包名（数据源键 + 跳转 src）。
  final String package;

  /// 插件显示名（分区标题用，空则退回包名）。
  final String name;

  /// 单源展示上限（沿用合并前每区 12 条）。
  static const int _maxItems = 12;

  /// 分区标题：「扩展名 · 最近更新」。多源同屏必须能区分来源，
  /// 不能再只写「最近更新」（三个分区三个同名标题无从辨认）。
  String _title(BuildContext context) {
    final label = name.isEmpty ? package : name;
    return '$label · ${FlutterI18n.translate(context, 'home.recentUpdates')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(pluginLatestProvider(package));
    final title = _title(context);
    return value.when(
      data: (items) {
        final gridItems = items.take(_maxItems).toList();
        // 空源整区隐藏（不占位、不留空标题）。
        if (gridItems.isEmpty) {
          return const SliverToBoxAdapter(child: SizedBox.shrink());
        }
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: SectionHeader(
                title: title,
                trailing: GestureDetector(
                  // 去该源主页（「最新+搜索」一体），不是全局搜索页。
                  onTap: () => pushOnce(
                    context,
                    '${AppRoutes.source}?${RouteQueryKeys.src}=${Uri.encodeComponent(package)}',
                  ),
                  child: Text(
                    FlutterI18n.translate(context, 'home.more'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
            SliverPosterGrid(
              itemCount: gridItems.length,
              coverUrlOf: (i) => gridItems[i].cover,
              itemBuilder: (context, i, cardWidth) {
                final item = gridItems[i];
                // 诊断：封面为空时只剩占位图，需能分清是插件没给
                // cover 还是 URL 不可达。
                if (item.cover.isEmpty) {
                  AppLogger.w(
                    LogTag.home,
                    'empty cover: $package ${item.title}',
                  );
                }
                final heroTag = item.cover.isEmpty
                    ? ''
                    : '${HeroTagPrefixes.latest}$package:${item.cover}';
                return BangumiCard(
                  coverUrl: item.cover,
                  title: item.title,
                  update: item.update,
                  width: cardWidth,
                  heroTag: heroTag,
                  onTap: () => pushOnce(
                    context,
                    playerLocation(
                      bangumi: item.url,
                      src: package,
                      title: item.title,
                      cover: item.cover,
                      htag: heroTag,
                    ),
                  ),
                );
              },
            ),
          ],
        );
      },
      loading: () => SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(child: SectionHeader(title: title)),
          // 每源只占一行骨架：多源并发加载时首屏不被骨架淹没。
          const SliverToBoxAdapter(child: SkeletonBangumiGrid(rows: 1)),
        ],
      ),
      error: (error, _) => SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(child: SectionHeader(title: title)),
          SliverToBoxAdapter(
            child: SectionError(
              error: error,
              onRetry: () => ref.invalidate(pluginLatestProvider(package)),
            ),
          ),
        ],
      ),
    );
  }
}
