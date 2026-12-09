import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routes.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/bangumi_card.dart';
import '../../../core/widgets/skeleton.dart';
import '../providers/home_providers.dart';
import 'section_header.dart';

/// 首页「最近更新」合并分区（用户 2026-11-20 定的演进方向）：
/// 全部已安装插件的 latest 第一页并发拉取，按源轮流交错混排，
/// 单分区展示（两列网格、总数封顶 [_maxItems]），不再按源分多个区。
class MergedLatestSection extends ConsumerWidget {
  const MergedLatestSection({super.key});

  /// 合并区总条数（帧未规定，沿用此前每区 12 的上限）。
  static const int _maxItems = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(mergedLatestProvider);
    final title = FlutterI18n.translate(context, 'home.recentUpdates');
    return value.when(
      data: (items) {
        final gridItems = items.take(_maxItems).toList();
        if (gridItems.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: title,
              trailing: GestureDetector(
                // 用户拍板：去源主页（该源「最新+搜索」一体），不是搜索页；
                // 默认源 = 首条可见内容的来源。
                onTap: () => context.push(
                  '${AppRoutes.source}?src=${Uri.encodeComponent(gridItems.first.sourcePackage)}',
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
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.space4,
                0,
                AppTokens.space4,
                9,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const gap = 10.0;
                  final cardWidth = (constraints.maxWidth - gap) / 2;
                  // 用户拍板 2026-12-01：网格随海报比例变化 → 瀑布流，
                  // 两列独立堆叠（竖海报高、横海报矮，不留行内空档）。
                  return MasonryGridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: 2,
                    mainAxisSpacing: gap,
                    crossAxisSpacing: gap,
                    itemCount: gridItems.length,
                    itemBuilder: (context, i) {
                      final hit = gridItems[i];
                      // 诊断：封面为空时首页只剩占位图，需要能定位是
                      // 插件没给 cover 还是 URL 不可达。
                      if (hit.item.cover.isEmpty) {
                        AppLogger.w(
                          'home',
                          'empty cover: ${hit.sourcePackage} ${hit.item.title}',
                        );
                      }
                      final heroTag = hit.item.cover.isEmpty
                          ? ''
                          : 'ml:${hit.sourcePackage}:${hit.item.cover}';
                      return BangumiCard(
                        coverUrl: hit.item.cover,
                        title: hit.item.title,
                        update: hit.item.update,
                        width: cardWidth,
                        heroTag: heroTag,
                        onTap: () => context.push(
                          '${AppRoutes.player}'
                          '?bangumi=${Uri.encodeComponent(hit.item.url)}'
                          '&src=${Uri.encodeComponent(hit.sourcePackage)}'
                          '&title=${Uri.encodeComponent(hit.item.title)}'
                          '&cover=${Uri.encodeComponent(hit.item.cover)}'
                          '&htag=${Uri.encodeComponent(heroTag)}',
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        );
      },
      loading: () => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: title),
          // 骨架屏占位（帧 86:213 范式），与数据态网格同形。
          const SkeletonBangumiGrid(),
        ],
      ),
      error: (error, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: title),
          SectionError(
            error: error,
            onRetry: () => ref.invalidate(mergedLatestProvider),
          ),
        ],
      ),
    );
  }
}
