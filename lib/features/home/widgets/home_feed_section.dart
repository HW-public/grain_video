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

/// 首页当前分类 Tab 下的顺序分批海报网格（sliver）。
///
/// 按扩展顺序逐源加载，每批展示 [kHomeFeedBatchSize] 条（推荐用各源 latest
/// 第 1 页，电影 / 综艺用各源 category 第 1 页）：当前源取尽才接下一个源，
/// 触底由首页滚动监听驱动追加。不按源分块、无分区标题；每张卡点按带所属包
/// 的 src 跳转播放页。网格走 [SliverPosterGrid] 懒构建。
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
    final skeleton = SliverToBoxAdapter(
      child: SkeletonBangumiGrid(
        rows: 2,
        padding: layout.gridPadding,
        gap: layout.gridGap,
      ),
    );
    return value.when(
      skipLoadingOnReload: true,
      data: (view) {
        if (view.items.isEmpty) {
          return view.loadingMore
              ? skeleton
              : SliverToBoxAdapter(
                  child: SectionEmpty(
                    message: FlutterI18n.translate(context, 'home.feedEmpty'),
                  ),
                );
        }
        return SliverMainAxisGroup(
          slivers: [
            SliverPosterGrid(
              itemCount: view.items.length,
              coverUrlOf: (i) => view.items[i].item.cover,
              padding: layout.gridPadding,
              mainAxisSpacing: layout.gridGap,
              crossAxisSpacing: layout.gridGap,
              itemBuilder: (context, i, cardWidth) {
                final feed = view.items[i];
                final item = feed.item;
                final package = feed.package;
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
            if (view.hasMore || view.loadingMore)
              SliverToBoxAdapter(
                key: const ValueKey('home-feed-footer'),
                child: Padding(
                  padding: EdgeInsets.only(top: layout.gridGap, bottom: 16),
                  child: Center(
                    child: view.loadingMore
                        ? const SizedBox(
                            key: ValueKey('home-feed-loading-more'),
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
          ],
        );
      },
      loading: () => skeleton,
      error: (error, _) => SliverToBoxAdapter(
        child: SectionError(
          error: error,
          onRetry: () => retryHomeFeed(ref, tab),
        ),
      ),
    );
  }
}
