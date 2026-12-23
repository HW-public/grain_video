import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/adaptive_cover.dart';
import 'package:grain_video/core/widgets/hero_cover.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/core/widgets/skeleton_list_rows.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/features/me/utils/date_format.dart';
import 'package:grain_video/features/me/providers/me_providers.dart';
import 'package:grain_video/features/me/widgets/me_empty_state.dart';
import 'package:grain_video/core/constants/hero_tags.dart';
import 'package:grain_video/core/constants/route_queries.dart';

/// 追番列表：2:3 封面行 + 进度文案 + 空态（「状态-空态」帧范式）。
///
/// 点击跳详情（src/url 参数为假定契约，待详情页定稿对齐）。
class FollowsPage extends ConsumerWidget {
  const FollowsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final follows = ref.watch(followsListProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(FlutterI18n.translate(context, 'me.followsTitle')),
      ),
      body: AsyncView(
        value: follows,
        loading: const SkeletonListRows(
          coverWidth: 64,
          coverHeight: 96,
          rowGap: AppTokens.space3,
          padding: EdgeInsets.all(AppTokens.space4),
          showSummary: false,
        ),
        onRetry: () => ref.invalidate(followsListProvider),
        builder: (context, items) {
          if (items.isEmpty) {
            return MeEmptyState(
              icon: Icons.live_tv_outlined,
              title: FlutterI18n.translate(context, 'me.emptyFollowsTitle'),
              hint: FlutterI18n.translate(context, 'me.emptyFollowsHint'),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(AppTokens.space4),
            itemCount: items.length,
            separatorBuilder: (_, _) =>
                const SizedBox(height: AppTokens.space3),
            itemBuilder: (context, index) => _FollowItem(
              item: items[index],
              onTap: () => _openDetail(context, items[index]),
            ),
          );
        },
      ),
    );
  }

  void _openDetail(BuildContext context, Follow item) {
    final heroTag = item.cover.isEmpty
        ? ''
        : '${HeroTagPrefixes.follows}${item.sourcePackage}:${item.cover}';
    context.push(
      playerLocation(
        bangumi: item.bangumiUrl,
        src: item.sourcePackage,
        title: item.title,
        cover: item.cover,
        htag: heroTag,
      ),
    );
  }
}

class _FollowItem extends StatelessWidget {
  const _FollowItem({required this.item, required this.onTap});

  final Follow item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final progress = _progressText(context);
    return InkWell(
      borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      onTap: onTap,
      child: Row(
        children: [
          _Poster(
            url: item.cover,
            heroTag: item.cover.isEmpty
                ? ''
                : '${HeroTagPrefixes.follows}${item.sourcePackage}:${item.cover}',
          ),
          const SizedBox(width: AppTokens.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppTokens.space1),
                Text(
                  progress,
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurface.withValues(alpha: 0.65),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppTokens.space1),
                Text(
                  '${FlutterI18n.translate(context, 'me.updatedAt')}'
                  ' ${formatMeDate(item.updatedAt)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: cs.onSurface.withValues(alpha: 0.45),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right,
            size: 18,
            color: cs.onSurface.withValues(alpha: 0.45),
          ),
        ],
      ),
    );
  }

  String _progressText(BuildContext context) {
    if (item.currentEpisode <= 0) {
      return FlutterI18n.translate(context, 'me.followNotStarted');
    }
    final episode = FlutterI18n.translate(
      context,
      'me.followEpisode',
      translationParams: {'n': '${item.currentEpisode}'},
    );
    if (item.totalEpisode > 0) {
      final total = FlutterI18n.translate(
        context,
        'me.followTotal',
        translationParams: {'n': '${item.totalEpisode}'},
      );
      return '$episode / $total';
    }
    return episode;
  }
}

/// 2:3 封面占位：无图时用浅绿底 + 图标。
class _Poster extends StatelessWidget {
  const _Poster({required this.url, this.heroTag = ''});

  final String url;
  final String heroTag;

  @override
  Widget build(BuildContext context) {
    const width = 64.0;
    const height = width / AppTokens.coverRatioComic;
    final radius = BorderRadius.circular(AppTokens.space2);
    if (url.isEmpty) {
      final cs = Theme.of(context).colorScheme;
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: cs.primary.withValues(alpha: 0.15),
          borderRadius: radius,
        ),
        child: Icon(Icons.movie_outlined, size: 24, color: cs.primary),
      );
    }
    return ClipRRect(
      borderRadius: radius,
      child: HeroCover(
        tag: heroTag,
        child: AdaptiveCover(url: url, width: width, height: height),
      ),
    );
  }
}
