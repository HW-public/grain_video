import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/nav/push_guard.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/adaptive_cover.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/core/widgets/hero_cover.dart';
import 'package:grain_video/core/widgets/async_view.dart';
import 'package:grain_video/core/widgets/skeleton_list_rows.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/features/me/utils/date_format.dart';
import 'package:grain_video/features/me/providers/favorites_actions.dart';
import 'package:grain_video/features/me/providers/me_providers.dart';
import 'package:grain_video/features/me/widgets/me_empty_state.dart';
import 'package:grain_video/features/me/widgets/tablet_poster_cover.dart';
import 'package:grain_video/core/constants/log_tags.dart';
import 'package:grain_video/core/constants/hero_tags.dart';
import 'package:grain_video/core/constants/route_queries.dart';

/// 我的收藏列表：手机按 Figma 帧 233:1264（单列封面行）；
/// iPad 竖屏按 301:1849（4 列海报网格 183×244）、横屏按 301:1857
/// （6 列海报网格 176×234），顶部计数 + 追番状态筛选 + 编辑多选删除。
class FavoritesPage extends ConsumerStatefulWidget {
  const FavoritesPage({super.key});

  @override
  ConsumerState<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends ConsumerState<FavoritesPage> {
  /// 编辑模式与选中集合（按 bangumiUrl 去重键）。
  var _editMode = false;
  final _selected = <String>{};

  /// 平板顶部筛选：0=全部，1=追更中（未完结），2=已完结。
  var _filter = 0;

  void _toggleEdit() {
    setState(() {
      _editMode = !_editMode;
      _selected.clear();
    });
  }

  Future<void> _refresh() async {
    try {
      final _ = await ref.refresh(favoritesListProvider.future);
    } on Object catch (e) {
      AppLogger.w(LogTag.me, 'refresh favorites failed', e);
    }
  }

  Future<void> _removeSelected(List<Favorite> items) async {
    final targets = items
        .where((e) => _selected.contains(e.bangumiUrl))
        .toList();
    try {
      // 显式 remove：列表可能未刷新，用 toggle 会读到 false 而「删除变收藏」。
      await ref.read(favoritesActionsProvider).removeAll(targets);
      _toggleEdit();
    } on Object catch (e) {
      AppLogger.w(LogTag.me, 'remove favorites failed', e);
      if (!mounted) return;
      showAppToast(
        context,
        friendlyError(context, e),
        icon: Icons.error_outline,
      );
    }
  }

  Future<void> _removeSingle(Favorite item) async {
    try {
      await ref.read(favoritesActionsProvider).remove(item);
    } on Object catch (e) {
      AppLogger.w(LogTag.me, 'remove favorite failed', e);
      if (!mounted) return;
      showAppToast(
        context,
        friendlyError(context, e),
        icon: Icons.error_outline,
      );
    }
  }

  void _openDetail(BuildContext context, Favorite item) {
    final heroTag = item.cover.isEmpty
        ? ''
        : '${HeroTagPrefixes.favorites}${item.sourcePackage}:${item.cover}';
    pushOnce(
      context,
      playerLocation(
        bangumi: item.bangumiUrl,
        src: item.sourcePackage,
        title: item.title,
        cover: item.cover,
        htag: heroTag,
      ),
    );
  }

  Widget _emptyState() {
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: MeEmptyState(
            icon: Icons.star_outline,
            title: FlutterI18n.translate(context, 'me.emptyFavoritesTitle'),
            hint: FlutterI18n.translate(context, 'me.emptyFavoritesHint'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final favorites = ref.watch(favoritesListProvider);
    final cs = Theme.of(context).colorScheme;
    final isTablet = !Breakpoints.isHandset(MediaQuery.sizeOf(context));
    if (isTablet) return _buildTablet(context, cs, favorites);

    return Scaffold(
      appBar: AppBar(
        title: Text(FlutterI18n.translate(context, 'me.favoritesTitle')),
        actions: [
          favorites.maybeWhen(
            data: (items) => items.isEmpty
                ? const SizedBox.shrink()
                : TextButton(
                    onPressed: _toggleEdit,
                    child: Text(
                      FlutterI18n.translate(
                        context,
                        _editMode ? 'me.done' : 'me.edit',
                      ),
                      style: TextStyle(fontSize: 14, color: cs.primary),
                    ),
                  ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      bottomNavigationBar: _editMode && _selected.isNotEmpty
          ? _DeleteBar(
              count: _selected.length,
              onDelete: () => favorites.whenData(_removeSelected),
            )
          : null,
      body: RefreshIndicator(
        color: cs.primary,
        onRefresh: _refresh,
        child: AsyncView(
          value: favorites,
          loading: const SkeletonListRows(),
          onRetry: () => ref.invalidate(favoritesListProvider),
          builder: (context, items) {
            if (items.isEmpty) return _emptyState();
            // 懒构建（K-22）：收藏可有数百条，全量 ListView(children:) 会在
            // 首帧构建全部行（含封面）。首行计数、末行页脚各占一格。
            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.space4,
                vertical: AppTokens.space2,
              ),
              itemCount: items.length + 2,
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
                        'me.totalFavorites',
                        translationParams: {'count': '${items.length}'},
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                  );
                }
                if (index == items.length + 1) {
                  return Padding(
                    padding: const EdgeInsets.only(
                      top: AppTokens.space6,
                      left: AppTokens.space1,
                    ),
                    child: Text(
                      FlutterI18n.translate(context, 'me.onlyLocalFavorites'),
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                  );
                }
                final item = items[index - 1];
                return _FavoriteItem(
                  item: item,
                  editMode: _editMode,
                  selected: _selected.contains(item.bangumiUrl),
                  onTap: () {
                    if (_editMode) {
                      setState(() {
                        if (!_selected.remove(item.bangumiUrl)) {
                          _selected.add(item.bangumiUrl);
                        }
                      });
                    } else {
                      _openDetail(context, item);
                    }
                  },
                  onRemove: () => _removeSingle(item),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Follow? _followFor(Favorite item, Map<String, Follow> followByKey) {
    return followByKey['${item.sourcePackage}|${item.bangumiUrl}'];
  }

  /// 已完结判定：有追番记录且已知总集数时，当前进度达到总集数。
  bool _isCompleted(Favorite item, Map<String, Follow> followByKey) {
    final follow = _followFor(item, followByKey);
    if (follow == null || follow.totalEpisode <= 0) return false;
    return follow.currentEpisode >= follow.totalEpisode;
  }

  Widget _buildTablet(
    BuildContext context,
    ColorScheme cs,
    AsyncValue<List<Favorite>> favorites,
  ) {
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    final followList = ref
        .watch(favoritesFollowsProvider)
        .maybeWhen(data: (v) => v, orElse: () => const <Follow>[]);
    final followByKey = <String, Follow>{
      for (final f in followList) '${f.sourcePackage}|${f.bangumiUrl}': f,
    };

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 52,
        titleSpacing: 4,
        title: Text(
          FlutterI18n.translate(context, 'me.favoritesTitle'),
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        actions: [
          favorites.maybeWhen(
            data: (items) => items.isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(right: AppTokens.space4),
                    child: TextButton(
                      onPressed: _toggleEdit,
                      child: Text(
                        FlutterI18n.translate(
                          context,
                          _editMode ? 'me.done' : 'me.edit',
                        ),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTokens.brandDeep,
                        ),
                      ),
                    ),
                  ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      bottomNavigationBar: _editMode && _selected.isNotEmpty
          ? _DeleteBar(
              count: _selected.length,
              onDelete: () => favorites.whenData(_removeSelected),
            )
          : null,
      body: RefreshIndicator(
        color: cs.primary,
        onRefresh: _refresh,
        child: AsyncView(
          value: favorites,
          loading: const SkeletonListRows(),
          onRetry: () => ref.invalidate(favoritesListProvider),
          builder: (context, items) {
            if (items.isEmpty) return _emptyState();

            var doneCount = 0;
            for (final e in items) {
              if (_isCompleted(e, followByKey)) doneCount++;
            }
            final followingCount = items.length - doneCount;
            final visible = switch (_filter) {
              1 => items.where((e) => !_isCompleted(e, followByKey)).toList(),
              2 => items.where((e) => _isCompleted(e, followByKey)).toList(),
              _ => items,
            };

            final cols = portrait ? 4 : 6;
            final availW = MediaQuery.sizeOf(context).width - 48;
            final cardW = (availW - 18 * (cols - 1)) / cols;
            final coverH = cardW * (portrait ? 244 / 183 : 234 / 176);
            final cellH = coverH + 45;

            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(height: portrait ? 28 : 20),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Text(
                          FlutterI18n.translate(
                            context,
                            'me.totalFavorites',
                            translationParams: {'count': '${items.length}'},
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            height: 15 / 12,
                            color: Color(0xFF9C93A1),
                          ),
                        ),
                      ),
                      SizedBox(height: portrait ? 8 : 7),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Row(
                          children: [
                            _FilterChip(
                              label: FlutterI18n.translate(
                                context,
                                'me.filterAll',
                                translationParams: {'count': '${items.length}'},
                              ),
                              active: _filter == 0,
                              onTap: () => setState(() => _filter = 0),
                            ),
                            const SizedBox(width: 10),
                            _FilterChip(
                              label: FlutterI18n.translate(
                                context,
                                'me.filterFollowing',
                                translationParams: {'count': '$followingCount'},
                              ),
                              active: _filter == 1,
                              onTap: () => setState(() => _filter = 1),
                            ),
                            const SizedBox(width: 10),
                            _FilterChip(
                              label: FlutterI18n.translate(
                                context,
                                'me.filterDone',
                                translationParams: {'count': '$doneCount'},
                              ),
                              active: _filter == 2,
                              onTap: () => setState(() => _filter = 2),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: portrait ? 19 : 18),
                    ],
                  ),
                ),
                if (visible.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Text(
                        FlutterI18n.translate(
                          context,
                          'me.emptyFavoritesTitle',
                        ),
                        style: TextStyle(
                          fontSize: 14,
                          color: cs.onSurface.withValues(alpha: 0.5),
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        crossAxisSpacing: 18,
                        mainAxisSpacing: portrait ? 15 : 17,
                        childAspectRatio: cardW / cellH,
                      ),
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final item = visible[index];
                        final follow = _followFor(item, followByKey);
                        final completed = _isCompleted(item, followByKey);
                        double? progress;
                        Widget? bottomBadge;
                        if (!completed &&
                            follow != null &&
                            follow.totalEpisode > 0 &&
                            follow.currentEpisode > 0) {
                          progress =
                              follow.currentEpisode / follow.totalEpisode;
                          bottomBadge = _ProgressBadge(
                            text: FlutterI18n.translate(
                              context,
                              'me.watchEpProgress',
                              translationParams: {
                                'cur': '${follow.currentEpisode}',
                                'total': '${follow.totalEpisode}',
                              },
                            ),
                          );
                        }
                        return _FavTabletCard(
                          item: item,
                          coverHeight: coverH,
                          progress: progress,
                          topBadge: completed ? const _DoneBadge() : null,
                          bottomBadge: bottomBadge,
                          editMode: _editMode,
                          selected: _selected.contains(item.bangumiUrl),
                          onTap: () {
                            if (_editMode) {
                              setState(() {
                                if (!_selected.remove(item.bangumiUrl)) {
                                  _selected.add(item.bangumiUrl);
                                }
                              });
                            } else {
                              _openDetail(context, item);
                            }
                          },
                          onLongPress: _editMode
                              ? null
                              : () =>
                                    showAppConfirmDialog(
                                      context,
                                      title: FlutterI18n.translate(
                                        context,
                                        'me.removeFavorite',
                                      ),
                                      message: item.title,
                                      cancelLabel: FlutterI18n.translate(
                                        context,
                                        'me.cancel',
                                      ),
                                      confirmLabel: FlutterI18n.translate(
                                        context,
                                        'me.delete',
                                      ),
                                      danger: true,
                                    ).then((ok) {
                                      if (ok == true) _removeSingle(item);
                                    }),
                        );
                      }, childCount: visible.length),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 40, 24, 32),
                    child: Text(
                      FlutterI18n.translate(context, 'me.onlyLocalFavorites'),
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
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minWidth: 78),
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: active ? const Color(0xFFE5F8EF) : cs.surface,
          borderRadius: BorderRadius.circular(14),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            height: 15 / 12,
            color: active ? AppTokens.brandDeep : const Color(0xFF6E6373),
          ),
        ),
      ),
    );
  }
}

class _DoneBadge extends StatelessWidget {
  const _DoneBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 20,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5),
      ),
      alignment: Alignment.center,
      child: Text(
        FlutterI18n.translate(context, 'me.badgeDone'),
        maxLines: 1,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w500,
          height: 12 / 10,
          color: Color(0xFF6E6373),
        ),
      ),
    );
  }
}

class _ProgressBadge extends StatelessWidget {
  const _ProgressBadge({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 76),
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: const Color(0xBD16241F),
        borderRadius: BorderRadius.circular(6),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        maxLines: 1,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w500,
          height: 12 / 10,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _FavTabletCard extends StatelessWidget {
  const _FavTabletCard({
    required this.item,
    required this.coverHeight,
    required this.onTap,
    this.progress,
    this.topBadge,
    this.bottomBadge,
    required this.editMode,
    required this.selected,
    this.onLongPress,
  });

  final Favorite item;
  final double coverHeight;
  final double? progress;
  final Widget? topBadge;
  final Widget? bottomBadge;
  final bool editMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final dateText = formatMeDate(item.createdAt).substring(5);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: coverHeight + 45,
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
                      : '${HeroTagPrefixes.favorites}${item.sourcePackage}:${item.cover}',
                  width: double.infinity,
                  height: coverHeight,
                  progress: progress,
                  progressTrackColor: Colors.white.withValues(alpha: 0.4),
                  topLeft: topBadge,
                  bottomLeft: bottomBadge,
                  editSelected: editMode ? selected : null,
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
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: coverHeight + 30,
                height: 15,
                child: Text(
                  '${item.sourcePackage} · '
                  '${FlutterI18n.translate(context, 'me.favoritedAt')} $dateText',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 15 / 12,
                    color: Color(0xFF9C93A1),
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

/// 编辑模式下底部的删除条。
class _DeleteBar extends StatelessWidget {
  const _DeleteBar({required this.count, required this.onDelete});

  final int count;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.space4),
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppTokens.danger,
            minimumSize: const Size.fromHeight(44),
          ),
          onPressed: onDelete,
          child: Text(
            FlutterI18n.translate(
              context,
              'me.deleteSelected',
              translationParams: {'count': '$count'},
            ),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

class _FavoriteItem extends StatelessWidget {
  const _FavoriteItem({
    required this.item,
    required this.editMode,
    required this.selected,
    required this.onTap,
    required this.onRemove,
  });

  final Favorite item;
  final bool editMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTokens.space2),
        child: Row(
          children: [
            if (editMode)
              Padding(
                padding: const EdgeInsets.only(right: AppTokens.space2),
                child: Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 22,
                  color: selected
                      ? cs.primary
                      : cs.onSurface.withValues(alpha: 0.45),
                ),
              ),
            _Poster(
              url: item.cover,
              heroTag: item.cover.isEmpty
                  ? ''
                  : '${HeroTagPrefixes.favorites}${item.sourcePackage}:${item.cover}',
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
                    item.sourcePackage,
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurface.withValues(alpha: 0.65),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: AppTokens.space1),
                  Text(
                    '${FlutterI18n.translate(context, 'me.favoritedAt')} '
                    '${formatMeDate(item.createdAt)}',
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
            if (!editMode)
              PopupMenuButton<String>(
                icon: Icon(
                  Icons.more_vert,
                  size: 20,
                  color: cs.onSurface.withValues(alpha: 0.45),
                ),
                onSelected: (_) => onRemove(),
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'remove',
                    child: Text(
                      FlutterI18n.translate(context, 'me.removeFavorite'),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// 2:3 封面占位：无图时用浅绿底 + 图标。
class _Poster extends StatelessWidget {
  const _Poster({required this.url, this.heroTag = ''});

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
        child: Icon(Icons.image_outlined, size: 24, color: cs.primary),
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
