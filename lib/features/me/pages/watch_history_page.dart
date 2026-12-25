import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/layout/breakpoints.dart';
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
import 'package:grain_video/features/me/widgets/tablet_poster_cover.dart';
import 'package:grain_video/core/constants/hero_tags.dart';
import 'package:grain_video/core/constants/route_queries.dart';

/// 我的历史列表：手机按 Figma 帧 233:1298（分组行列表）；
/// iPad 竖屏按 301:1985（4 列 183×244）、横屏按 301:1995（6 列 176×204）
/// 海报网格，保留「今天/昨天/日期」分组头、顶部清空与本机保存页脚。
/// 手机与平板条目均支持左滑露出删除。
class WatchHistoryPage extends ConsumerWidget {
  const WatchHistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(watchHistoryListProvider);
    final cs = Theme.of(context).colorScheme;
    final isTablet = !Breakpoints.isHandset(MediaQuery.sizeOf(context));
    if (isTablet) return _buildTablet(context, ref, history, cs);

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
            if (items.isEmpty) return _emptyView(context);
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
                      _groupLabelText(context, slot.label),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                  );
                }
                final item = items[slot.index];
                return _swipeTile(
                  ref,
                  item,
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

  Widget _buildTablet(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<WatchHistory>> history,
    ColorScheme cs,
  ) {
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 52,
        titleSpacing: 4,
        title: Text(
          FlutterI18n.translate(context, 'me.historyTitle'),
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        actions: [
          history.maybeWhen(
            data: (items) => items.isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(right: AppTokens.space4),
                    child: TextButton(
                      onPressed: () =>
                          _confirmClear(context, ref, items.length),
                      child: Text(
                        FlutterI18n.translate(context, 'me.clear'),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 17 / 14,
                          color: AppTokens.danger,
                        ),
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
            if (items.isEmpty) return _emptyView(context);

            final groups = _groupedIndices(items);
            final cols = portrait ? 4 : 6;
            final availW = MediaQuery.sizeOf(context).width - 48;
            final cardW = (availW - 18 * (cols - 1)) / cols;
            final coverH = portrait ? cardW * (244 / 183) : cardW * (204 / 176);
            final cellH = coverH + 61;
            final rowGap = portrait ? 19.0 : 17.0;

            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(height: portrait ? 28 : 20),
                        Text(
                          FlutterI18n.translate(
                            context,
                            'me.totalHistory',
                            translationParams: {'count': '${items.length}'},
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            height: 15 / 12,
                            color: Color(0xFF9C93A1),
                          ),
                        ),
                        const SizedBox(height: 9),
                      ],
                    ),
                  ),
                ),
                for (final group in groups) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        _groupLabelText(context, group.label),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: 16 / 13,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 10)),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        crossAxisSpacing: 18,
                        mainAxisSpacing: rowGap,
                        childAspectRatio: cardW / cellH,
                      ),
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final itemIndex = group.itemIndices[index];
                        final item = items[itemIndex];
                        return _swipeTile(
                          ref,
                          item,
                          child: _HistoryTabletCard(
                            item: item,
                            coverHeight: coverH,
                            onTap: () => _play(context, item),
                          ),
                        );
                      }, childCount: group.itemIndices.length),
                    ),
                  ),
                  SliverToBoxAdapter(child: SizedBox(height: rowGap)),
                ],
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                    child: Text(
                      FlutterI18n.translate(context, 'me.onlyLocalHistory'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 15 / 12,
                        color: Color(0xFF9C93A1),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _swipeTile(WidgetRef ref, WatchHistory item, {required Widget child}) {
    return SwipeDeleteTile(
      confirmTitleKey: 'me.deleteHistoryTitle',
      confirmHintKey: 'me.deleteHistoryHint',
      onDelete: () async =>
          ref.read(watchHistoryListProvider.notifier).remove(item.id),
      child: child,
    );
  }

  static String _groupLabelText(BuildContext context, String label) {
    return label.startsWith('me.')
        ? FlutterI18n.translate(context, label)
        : label;
  }

  static Widget _emptyView(BuildContext context) {
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: MeEmptyState(
            icon: Icons.history,
            title: FlutterI18n.translate(context, 'me.emptyHistoryTitle'),
            hint: FlutterI18n.translate(context, 'me.emptyHistoryHint'),
            actionLabel: FlutterI18n.translate(context, 'me.emptyGo'),
            onAction: () => context.go(AppRoutes.home),
          ),
        ),
      ],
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

  List<_HistoryGroup> _groupedIndices(List<WatchHistory> items) {
    final groups = <_HistoryGroup>[];
    for (var i = 0; i < items.length; i++) {
      final label = formatMeGroupLabel(items[i].updatedAt);
      if (groups.isEmpty || groups.last.label != label) {
        groups.add(_HistoryGroup(label, [i]));
      } else {
        groups.last.itemIndices.add(i);
      }
    }
    return groups;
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

class _HistoryGroup {
  _HistoryGroup(this.label, this.itemIndices);

  final String label;
  final List<int> itemIndices;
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

String _progressLineText(BuildContext context, WatchHistory item) {
  final time = _relativeTimeLabel(context, item.updatedAt);
  if (item.positionMs <= 0) return time;
  return '${FlutterI18n.translate(context, 'me.watchedTo')} '
      '${formatPositionClock(item.positionMs)} · $time';
}

String _relativeTimeLabel(BuildContext context, DateTime date) {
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

String _episodeLineText(WatchHistory item) {
  return item.episodeTitle.isEmpty
      ? item.sourcePackage
      : '${item.sourcePackage} · ${item.episodeTitle}';
}

class _HistoryTabletCard extends StatelessWidget {
  const _HistoryTabletCard({
    required this.item,
    required this.coverHeight,
    required this.onTap,
  });

  final WatchHistory item;
  final double coverHeight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: coverHeight + 61,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                top: 0,
                right: 0,
                child: TabletPosterCover(
                  url: item.cover,
                  heroTag: item.cover.isEmpty
                      ? ''
                      : '${HeroTagPrefixes.history}${item.id}',
                  width: double.infinity,
                  height: coverHeight,
                  progress: item.durationMs > 0
                      ? item.positionMs / item.durationMs
                      : 0.0,
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: coverHeight + 8,
                height: 17,
                child: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 17 / 14,
                    color: cs.onSurface,
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: coverHeight + 28,
                height: 15,
                child: Text(
                  _episodeLineText(item),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 15 / 12,
                    color: Color(0xFF9C93A1),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: coverHeight + 46,
                height: 15,
                child: Text(
                  _progressLineText(context, item),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 15 / 12,
                    color: Color(0xFF6E6373),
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

class _HistoryItem extends StatelessWidget {
  const _HistoryItem({
    required this.item,
    required this.isLatest,
    required this.onTap,
  });

  final WatchHistory item;
  final bool isLatest;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final episodeLine = _episodeLineText(item);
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
                    _progressLineText(context, item),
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
