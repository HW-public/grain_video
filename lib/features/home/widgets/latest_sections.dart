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
import '../../../extension/plugin_manager.dart';
import '../providers/home_providers.dart';
import 'section_header.dart';

/// 首页「最近更新」：每个已安装扩展一个独立分区（用户 2026-12-13）。
///
/// 每个源各自走 [pluginLatestProvider]，加载互不阻塞、失败互不牵连——
/// 慢源不再拖住首屏，装了几个扩展首页就出现几个分区。每源只拉第一页
/// （懒加载，不做无限翻页）；封面按图片真实宽高比自适配（竖海报高、
/// 横海报矮，见 [BangumiCard]），不为统一比例裁切横屏海报。
class LatestSections extends ConsumerWidget {
  const LatestSections({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(pluginManagerProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in entries)
          SourceLatestSection(
            package: entry.info.package,
            name: entry.info.name,
          ),
      ],
    );
  }
}

/// 单个扩展的「扩展名 · 最近更新」分区。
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
        if (gridItems.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: title,
              trailing: GestureDetector(
                // 去该源主页（「最新+搜索」一体），不是全局搜索页。
                onTap: () => context.push(
                  '${AppRoutes.source}?src=${Uri.encodeComponent(package)}',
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
                      final item = gridItems[i];
                      // 诊断：封面为空时只剩占位图，需能分清是插件没给
                      // cover 还是 URL 不可达。
                      if (item.cover.isEmpty) {
                        AppLogger.w(
                          'home',
                          'empty cover: $package ${item.title}',
                        );
                      }
                      final heroTag = item.cover.isEmpty
                          ? ''
                          : 'ml:$package:${item.cover}';
                      return BangumiCard(
                        coverUrl: item.cover,
                        title: item.title,
                        update: item.update,
                        width: cardWidth,
                        heroTag: heroTag,
                        onTap: () => context.push(
                          '${AppRoutes.player}'
                          '?bangumi=${Uri.encodeComponent(item.url)}'
                          '&src=${Uri.encodeComponent(package)}'
                          '&title=${Uri.encodeComponent(item.title)}'
                          '&cover=${Uri.encodeComponent(item.cover)}'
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
          // 每源只占一行骨架：多源并发加载时首屏不被骨架淹没。
          const SkeletonBangumiGrid(rows: 1),
        ],
      ),
      error: (error, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: title),
          SectionError(
            error: error,
            onRetry: () => ref.invalidate(pluginLatestProvider(package)),
          ),
        ],
      ),
    );
  }
}
