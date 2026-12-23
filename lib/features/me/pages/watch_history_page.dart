import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/nav/push_guard.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/core/widgets/adaptive_cover.dart';
import 'package:grain_video/core/widgets/hero_cover.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/core/widgets/skeleton_list_rows.dart';
import 'package:grain_video/core/widgets/swipe_delete_tile.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/features/me/utils/date_format.dart';
import 'package:grain_video/features/me/providers/me_providers.dart';
import 'package:grain_video/features/me/widgets/me_empty_state.dart';
import 'package:grain_video/core/constants/hero_tags.dart';
import 'package:grain_video/core/constants/route_queries.dart';

/// 我的历史列表，按 Figma 帧 233:1298「我的-历史」还原：
/// 红色清空（确认后清空）+ 副标题 + 今天/昨天/日期分组 +
/// 三行条目（来源·集数 / 看到进度·相对时间 / 续播）+ 本机保存页脚。
///
/// 保留左滑删除（Dismissible，设计稿未禁止）。
class WatchHistoryPage extends ConsumerWidget {
  const WatchHistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(watchHistoryListProvider);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(FlutterI18n.translate(context, 'me.historyTitle')),
        actions: [
          history.maybeWhen(
            data: (items) => items.isEmpty
                ? const SizedBox.shrink()
                : TextButton(
                    onPressed: () => _confirmClear(context, ref, items.length),
                    child: Text(
                      FlutterI18n.translate(context, 'me.clear'),
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppTokens.danger,
                      ),
                    ),
                  ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: cs.primary,
        onRefresh: () => ref.read(watchHistoryListProvider.notifier).refresh(),
        child: AsyncView(
          value: history,
          loading: const SkeletonListRows(),
          onRetry: () => ref.read(watchHistoryListProvider.notifier).refresh(),
          builder: (context, items) {
            if (items.isEmpty) {
              return CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: MeEmptyState(
                      icon: Icons.history,
                      title: FlutterI18n.translate(
                        context,
                        'me.emptyHistoryTitle',
                      ),
                      hint: FlutterI18n.translate(
                        context,
                        'me.emptyHistoryHint',
                      ),
                      actionLabel: FlutterI18n.translate(context, 'me.emptyGo'),
                      onAction: () => context.go(AppRoutes.home),
                    ),
                  ),
                ],
              );
            }
            // 懒构建（K-22）：历史条目会持续累积，全量 ListView(children:)
            // 首帧就把全部行（含封面）建出来。分组标题与条目一起编成槽位，
            // 只有进入视口的行才真正构建。
            final slots = _groupedSlots(items);
            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.space4,
                vertical: AppTokens.space2,
              ),
              itemCount: slots.length + 2,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(
                      left: AppTokens.space1,
                      bottom: AppTokens.space2,
                    ),
                    child: Text(
                      FlutterI18n.translate(
                        context,
                        'me.totalHistory',
                        translationParams: {'count': '${items.length}'},
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                  );
                }
                if (index == slots.length + 1) {
                  return Padding(
                    padding: const EdgeInsets.only(
                      top: AppTokens.space6,
                      left: AppTokens.space1,
                    ),
                    child: Text(
                      FlutterI18n.translate(context, 'me.onlyLocalHistory'),
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                  );
                }
                final slot = slots[index - 1];
                if (slot.isHeader) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.space1,
                      AppTokens.space3,
                      0,
                      AppTokens.space1,
                    ),
                    child: Text(
                      slot.label.startsWith('me.')
                          ? FlutterI18n.translate(context, slot.label)
                          : slot.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                  );
                }
                final item = items[slot.index];
                // 左滑露出删除按钮 → 点击 → 二次确认后移除。
                return SwipeDeleteTile(
                  confirmTitleKey: 'me.deleteHistoryTitle',
                  confirmHintKey: 'me.deleteHistoryHint',
                  onDelete: () async => ref
                      .read(watchHistoryListProvider.notifier)
                      .remove(item.id),
                  child: _HistoryItem(
                    item: item,
                    isLatest: slot.index == 0,
                    onTap: () => _play(context, item),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  /// 分组槽位：组标签变化处插入标题行（今天/昨天/日期），其余为条目索引。
  List<_HistorySlot> _groupedSlots(List<WatchHistory> items) {
    final slots = <_HistorySlot>[];
    String? lastLabel;
    for (var i = 0; i < items.length; i++) {
      final labelKey = formatMeGroupLabel(items[i].updatedAt);
      if (labelKey != lastLabel) {
        lastLabel = labelKey;
        slots.add(_HistorySlot.header(labelKey));
      }
      slots.add(_HistorySlot.item(i));
    }
    return slots;
  }

  Future<void> _confirmClear(
    BuildContext context,
    WidgetRef ref,
    int count,
  ) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: FlutterI18n.translate(context, 'me.clearHistoryTitle'),
      message: FlutterI18n.translate(
        context,
        'me.clearHistoryConfirm',
        translationParams: {'count': '$count'},
      ),
      cancelLabel: FlutterI18n.translate(context, 'me.cancel'),
      confirmLabel: FlutterI18n.translate(context, 'me.clear'),
      danger: true,
    );
    if (confirmed == true) {
      await ref.read(watchHistoryListProvider.notifier).clearAll();
    }
  }

  void _play(BuildContext context, WatchHistory item) {
    final heroTag = item.cover.isEmpty
        ? ''
        : '${HeroTagPrefixes.history}${item.id}';
    final location = playerLocation(
      ep: item.episodeUrl,
      src: item.sourcePackage,
      title: item.title,
      bangumi: item.bangumiUrl,
      cover: item.cover,
      htag: heroTag,
    );
    pushOnce(context, location);
  }
}

/// 历史列表的懒构建槽位：组标题行或条目索引（K-22）。
class _HistorySlot {
  const _HistorySlot._({required this.label, required this.index});

  factory _HistorySlot.header(String label) =>
      _HistorySlot._(label: label, index: -1);

  factory _HistorySlot.item(int index) =>
      _HistorySlot._(label: '', index: index);

  final String label;
  final int index;

  bool get isHeader => index < 0;
}

class _HistoryItem extends StatelessWidget {
  const _HistoryItem({
    required this.item,
    required this.isLatest,
    required this.onTap,
  });

  final WatchHistory item;
  final bool isLatest;
  final VoidCallback onTap;

  /// 第三行：看到 mm:ss · 相对时间；无进度时只显示相对时间。
  String _progressLine(BuildContext context) {
    final time = _relativeTime(context, item.updatedAt);
    if (item.positionMs <= 0) return time;
    return '${FlutterI18n.translate(context, 'me.watchedTo')} '
        '${formatPositionClock(item.positionMs)} · $time';
  }

  String _relativeTime(BuildContext context, DateTime date) {
    final now = DateTime.now();
    final diff = now.difference(date);
    if (diff.inMinutes < 1) {
      return FlutterI18n.translate(context, 'me.justNow');
    }
    if (diff.inHours < 1) {
      return FlutterI18n.translate(
        context,
        'me.minutesAgo',
        translationParams: {'count': '${diff.inMinutes}'},
      );
    }
    if (diff.inHours < 24) {
      return FlutterI18n.translate(
        context,
        'me.hoursAgo',
        translationParams: {'count': '${diff.inHours}'},
      );
    }
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(date.year, date.month, date.day);
    if (today.difference(day).inDays == 1) {
      return FlutterI18n.translate(context, 'me.yesterday');
    }
    return formatMeDate(date);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final episodeLine = item.episodeTitle.isEmpty
        ? item.sourcePackage
        : '${item.sourcePackage} · ${item.episodeTitle}';
    return InkWell(
      borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTokens.space2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Cover(
              url: item.cover,
              heroTag: item.cover.isEmpty
                  ? ''
                  : '${HeroTagPrefixes.history}${item.id}',
            ),
            const SizedBox(width: AppTokens.space3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: AppTokens.space1),
                  Text(
                    episodeLine,
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurface.withValues(alpha: 0.65),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: AppTokens.space1),
                  Text(
                    _progressLine(context),
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurface.withValues(alpha: 0.65),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (isLatest)
              Padding(
                padding: const EdgeInsets.only(top: AppTokens.space3),
                child: Text(
                  '${FlutterI18n.translate(context, 'me.playContinue')} ›',
                  style: TextStyle(fontSize: 13, color: cs.primary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 封面占位（设计稿统一 56×76 竖版槽）：无图时浅绿底 + 图标。
class _Cover extends StatelessWidget {
  const _Cover({required this.url, this.heroTag = ''});

  final String url;
  final String heroTag;

  @override
  Widget build(BuildContext context) {
    const width = 56.0;
    const height = 76.0;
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
        child: Icon(Icons.play_circle_outline, size: 24, color: cs.primary),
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
