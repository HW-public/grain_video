import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';

import '../../../core/layout/breakpoints.dart';
import '../../../core/nav/push_guard.dart';
import '../../../core/routes.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/bangumi_card.dart';
import '../../../extension/models.dart';
import '../../../extension/plugin_manager.dart';
import '../providers/search_providers.dart';
import '../widgets/search_input_bar.dart';

/// 源主页（用户拍板 2026-11-23）：单个插件的「最新 + 搜索」一体页。
///
/// 搜索栏为空 → 该源 latest 分页流（触底翻页）；提交关键词 → 只搜该源。
/// 入口：首页合并分区「更多 ›」（?src=插件 package）。
class SourcePage extends ConsumerStatefulWidget {
  const SourcePage({super.key, required this.package});

  final String package;

  @override
  ConsumerState<SourcePage> createState() => _SourcePageState();
}

class _SourcePageState extends ConsumerState<SourcePage> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  String _keyword = '';

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit(String keyword) {
    final k = keyword.trim();
    _focusNode.unfocus();
    setState(() => _keyword = k);
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(pluginManagerProvider);
    final entry = entries
        .where((e) => e.info.package == widget.package)
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(title: Text(entry?.info.name ?? widget.package)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SearchInputBar(
              controller: _controller,
              focusNode: _focusNode,
              hint: '在「${entry?.info.name ?? ''}」中搜索…',
              submitLabel: '搜索',
              onSubmitted: _submit,
              // 点清除 × 回该源 latest 流。
              onChanged: (v) {
                if (v.isEmpty && _keyword.isNotEmpty) {
                  setState(() => _keyword = '');
                }
              },
            ),
          ),
          Expanded(
            child: entry == null
                ? EmptyState(
                    icon: Icons.extension_outlined,
                    message: widget.package,
                  )
                : _keyword.isEmpty
                ? _LatestGrid(entry: entry)
                : _SearchResults(keyword: _keyword, package: widget.package),
          ),
        ],
      ),
    );
  }
}

/// 两列瀑布流卡片网格（用户拍板 2026-12-01：卡片高度随海报比例）。
/// 卡宽显式算给 BangumiCard（其封面按 width 定尺寸）；触底回调交给外层
/// NotificationListener 判读。
Widget _posterGrid({
  required BuildContext context,
  required List<BangumiItem> items,
  required String sourcePackage,
  required ScrollController controller,
  bool hasMore = false,
  bool loadingMore = false,
}) {
  return LayoutBuilder(
    builder: (context, constraints) {
      const padding = 16.0;
      const gap = PosterGrid.gap;
      final columns = PosterGrid.columns(constraints.maxWidth - padding * 2);
      final cardWidth = PosterGrid.cardWidth(
        constraints.maxWidth - padding * 2,
        columns,
      );
      return CustomScrollView(
        controller: controller,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: padding),
            sliver: SliverMasonryGrid.count(
              crossAxisCount: columns,
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
              childCount: items.length,
              itemBuilder: (context, i) {
                final item = items[i];
                final heroTag = item.cover.isEmpty
                    ? ''
                    : 'sp:$sourcePackage:${item.cover}';
                return BangumiCard(
                  coverUrl: item.cover,
                  title: item.title,
                  update: item.update,
                  width: cardWidth,
                  heroTag: heroTag,
                  onTap: () => pushOnce(
                    context,
                    '${AppRoutes.player}'
                    '?bangumi=${Uri.encodeComponent(item.url)}'
                    '&src=${Uri.encodeComponent(sourcePackage)}'
                    '&title=${Uri.encodeComponent(item.title)}'
                    '&cover=${Uri.encodeComponent(item.cover)}'
                    '&htag=${Uri.encodeComponent(heroTag)}',
                  ),
                );
              },
            ),
          ),
          if (hasMore || loadingMore)
            SliverToBoxAdapter(
              child: Center(
                child: loadingMore
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : const SizedBox(height: 24),
              ),
            ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 16)),
        ],
      );
    },
  );
}

/// 回到顶部按钮：滚动超过 [threshold] 浮现，点击平滑回顶。
class _BackToTop extends StatelessWidget {
  const _BackToTop({required this.visible, required this.controller});

  final bool visible;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: IgnorePointer(
        ignoring: !visible,
        child: Align(
          alignment: Alignment.bottomRight,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Material(
              color: AppTokens.darkBg.withValues(alpha: 0.72),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => controller.animateTo(
                  0,
                  duration: const Duration(milliseconds: 450),
                  curve: Curves.easeOutCubic,
                ),
                child: const Padding(
                  padding: EdgeInsets.all(10),
                  child: Icon(
                    Icons.arrow_upward,
                    size: 20,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 无关键词：该源 latest 分页流，触底翻页。
class _LatestGrid extends ConsumerStatefulWidget {
  const _LatestGrid({required this.entry});

  final PluginEntry entry;

  @override
  ConsumerState<_LatestGrid> createState() => _LatestGridState();
}

class _LatestGridState extends ConsumerState<_LatestGrid> {
  final ScrollController _controller = ScrollController();
  bool _showBackToTop = false;

  /// 本次触底请求在途（纯展示用；真正的并发闸在 notifier 内，K-09）。
  /// 不用 `value.isLoading`：loadMore 从不置 AsyncLoading，且重建由本页
  /// 自己触发才拿得到「转圈中」这一拍。
  bool _loadMorePending = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final show = _controller.offset > 400;
      if (show != _showBackToTop) setState(() => _showBackToTop = show);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _loadMore(SourceLatest notifier) {
    if (_loadMorePending) return;
    setState(() => _loadMorePending = true);
    notifier.loadMore().whenComplete(() {
      if (mounted) setState(() => _loadMorePending = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(sourceLatestProvider(widget.entry));

    return AsyncView<List<BangumiItem>>(
      value: value,
      // 首屏失败可就地重试，不用退出重进。
      onRetry: () => ref.invalidate(sourceLatestProvider(widget.entry)),
      builder: (context, items) {
        if (items.isEmpty) {
          return EmptyState(
            icon: Icons.video_library_outlined,
            message: widget.entry.info.name,
          );
        }
        final notifier = ref.read(sourceLatestProvider(widget.entry).notifier);
        final hasMore = notifier.hasMore;
        final loadingMore = _loadMorePending;

        final grid = RefreshIndicator(
          // 下拉刷新：重拉该源第一页（分页状态归位由 build 重建保证）。
          // RefreshIndicator 不消费错误，这里兜底避免未捕获异步异常。
          onRefresh: () async {
            try {
              // useResult：刷新结果本身不需要，但需“使用”返回值。
              final _ = await ref.refresh(
                sourceLatestProvider(widget.entry).future,
              );
            } on Object catch (e) {
              AppLogger.w('source', 'refresh failed', e);
            }
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.pixels >= n.metrics.maxScrollExtent - 200 &&
                  hasMore &&
                  !loadingMore) {
                _loadMore(notifier);
              }
              return false;
            },
            child: _posterGrid(
              context: context,
              items: items,
              sourcePackage: widget.entry.info.package,
              controller: _controller,
              hasMore: hasMore,
              loadingMore: loadingMore,
            ),
          ),
        );
        return Stack(
          children: [
            grid,
            _BackToTop(visible: _showBackToTop, controller: _controller),
          ],
        );
      },
    );
  }
}

class _SearchResults extends ConsumerStatefulWidget {
  const _SearchResults({required this.keyword, required this.package});

  final String keyword;
  final String package;

  @override
  ConsumerState<_SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends ConsumerState<_SearchResults> {
  final ScrollController _controller = ScrollController();
  bool _showBackToTop = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final show = _controller.offset > 400;
      if (show != _showBackToTop) setState(() => _showBackToTop = show);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final results = ref.watch(
      sourceSearchProvider((keyword: widget.keyword, package: widget.package)),
    );
    return AsyncView<List<BangumiItem>>(
      value: results,
      onRetry: () => ref.invalidate(
        sourceSearchProvider((
          keyword: widget.keyword,
          package: widget.package,
        )),
      ),
      builder: (context, items) {
        if (items.isEmpty) {
          return EmptyState(
            icon: Icons.search_off,
            message: '「${widget.keyword}」没有结果',
          );
        }
        final grid = RefreshIndicator(
          // 下拉刷新：重跑该关键词搜索。
          onRefresh: () => ref.refresh(
            sourceSearchProvider((
              keyword: widget.keyword,
              package: widget.package,
            )).future,
          ),
          child: _posterGrid(
            context: context,
            items: items,
            sourcePackage: widget.package,
            controller: _controller,
          ),
        );
        return Stack(
          children: [
            grid,
            _BackToTop(visible: _showBackToTop, controller: _controller),
          ],
        );
      },
    );
  }
}
