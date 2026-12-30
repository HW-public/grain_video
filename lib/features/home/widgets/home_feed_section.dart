import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/constants/hero_tags.dart';
import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/constants/route_queries.dart';
import 'package:grain_video/core/nav/push_guard.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/widgets/bangumi_card.dart';
import 'package:grain_video/core/widgets/skeleton_bangumi_grid.dart';
import 'package:grain_video/core/widgets/sliver_poster_grid.dart';
import 'package:grain_video/features/home/home_layout.dart';
import 'package:grain_video/features/home/providers/home_feed_providers.dart';
import 'package:grain_video/features/home/widgets/section_empty.dart';
import 'package:grain_video/features/home/widgets/section_error.dart';

/// 首页当前分类 Tab 下的跨扩展聚合海报网格（sliver）。
///
/// 推荐 = 各扩展 latest 第一页交错合并；电影 / 综艺 = 各支持扩展 category
/// 第一页交错合并。不按源分块、无分区标题；每张卡点按带所属包的 src
/// 跳转播放页。网格走 [SliverPosterGrid] 懒构建（只在进入视口时布局）。
///
/// 横向内边距与列间距随首页布局档位（见 [HomeLayout]）：手机 16/10、
/// 平板竖屏 24/12、平板横屏 0/13、桌面 32/16。
class HomeFeedSection extends ConsumerWidget {
  const HomeFeedSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(homeTabProvider);
    final value = ref.watch(homeFeedProvider(tab));
    final layout = HomeLayout.of(context);
    return value.when(
      // 下拉刷新等依赖重载时保留旧网格，避免整块闪回骨架。
      skipLoadingOnReload: true,
      data: (items) {
        if (items.isEmpty) {
          return SliverToBoxAdapter(
            child: SectionEmpty(
              message: FlutterI18n.translate(context, 'home.feedEmpty'),
            ),
          );
        }
        return SliverPosterGrid(
          itemCount: items.length,
          coverUrlOf: (i) => items[i].item.cover,
          padding: layout.gridPadding,
          mainAxisSpacing: layout.gridGap,
          crossAxisSpacing: layout.gridGap,
          itemBuilder: (context, i, cardWidth) {
            final feed = items[i];
            final item = feed.item;
            final package = feed.package;
            // 诊断：封面为空时只剩占位图，需能分清是插件没给
            // cover 还是 URL 不可达。
            if (item.cover.isEmpty) {
              AppLogger.w(LogTag.home, 'empty cover: $package ${item.title}');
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
        );
      },
      loading: () => SliverToBoxAdapter(
        child: SkeletonBangumiGrid(
          rows: 2,
          padding: layout.gridPadding,
          gap: layout.gridGap,
        ),
      ),
      error: (error, _) => SliverToBoxAdapter(
        child: SectionError(
          error: error,
          onRetry: () => retryHomeFeed(ref, tab),
        ),
      ),
    );
  }
}
