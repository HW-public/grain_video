import 'dart:async';

import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/extension/models.dart';
import 'package:grain_video/features/player/providers/bangumi_providers.dart';
import 'package:grain_video/features/player/providers/player_providers.dart';
import 'package:grain_video/features/player/providers/player_view_state.dart';
import 'package:grain_video/features/player/widgets/bangumi_action_bar.dart';
import 'package:grain_video/features/player/widgets/description_block.dart';
import 'package:grain_video/features/player/widgets/episode_list.dart';
import 'package:grain_video/features/player/widgets/player_batch_download_sheet.dart';
import 'package:grain_video/features/player/widgets/player_ep_sheet.dart';
import 'package:grain_video/features/player/widgets/player_sticky_episode_header_delegate.dart';

/// 竖屏正文层：标题/集数 + 收藏追番 + 选集列表（行内下载）+ 简介。
/// 独立于播放页壳：控制层显隐的 setState 不会重建它（避免 252 行
/// 选集列表跟着控制条闪烁/掉帧）。
class PlayerPortraitBody extends ConsumerStatefulWidget {
  const PlayerPortraitBody({
    super.key,
    this.backgroundColor,
    this.onCollapsePanel,
  });

  /// 默认竖屏浅底 playerPageBg；平板分栏右栏传纯白 surface。
  final Color? backgroundColor;

  /// 非空时标题左侧显示收起面板按钮（平板横屏分栏右栏传入，点击进全屏）；
  /// 竖屏与手机保持 null，标题布局不变。
  final VoidCallback? onCollapsePanel;

  @override
  ConsumerState<PlayerPortraitBody> createState() => _PlayerPortraitBodyState();
}

class _PlayerPortraitBodyState extends ConsumerState<PlayerPortraitBody> {
  final _scroll = ScrollController();
  final _currentRowKey = GlobalKey();
  String? _lastAligned;
  var _groupStart = 0;
  var _descending = false;

  /// 重建后的第一次对齐检查：PageStorage 恢复了滚动位置就跳过自动定位。
  var _didRestoreScrollCheck = false;

  /// 首次进入播放页不自动滚到当前集（用户 2026-12-04：一进来就被滚走，
  /// 顶部只剩标题与操作行）。之后切集（signature 变化）才跟随对齐。
  var _didInitialAlign = false;
  String? _showSig;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// 首次出选集/换集后自动定位当前集。4 列网格每行 48+10=58px，
  /// 先按行高跳到附近（只构建视口内格子），再 ensureVisible 精确对齐。
  void _scheduleCurrentAlignment(PlayerViewState state) {
    final index = state.currentEpIndex;
    if (index < 0 || state.episodes.isEmpty) return;
    final args = state.args;
    final signature = '${args.src}|${args.bangumi}|$index';
    if (_lastAligned == signature) return;
    if (!_didInitialAlign) {
      _didInitialAlign = true;
      _lastAligned = signature;
      return;
    }
    if (index < _groupStart || index >= _groupStart + episodeGroupSize) return;
    _lastAligned = signature;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _lastAligned != signature) return;
      if (!_scroll.hasClients) {
        _lastAligned = null; // 等下一次 build 重试
        return;
      }
      if (!_didRestoreScrollCheck) {
        _didRestoreScrollCheck = true;
        if (_scroll.position.pixels > 0) {
          return;
        }
      }
      final localIndex = index - _groupStart;
      final displayIndex = _descending
          ? episodeGroupEnd(_groupStart, state.episodes.length) -
                _groupStart -
                1 -
                localIndex
          : localIndex;
      final target = ((displayIndex ~/ 4) * SliverEpisodeGrid.rowStride)
          .clamp(0.0, _scroll.position.maxScrollExtent)
          .toDouble();
      _scroll.jumpTo(target);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _lastAligned != signature) return;
        final cellContext = _currentRowKey.currentContext;
        if (cellContext == null) return;
        Scrollable.ensureVisible(
          cellContext,
          alignment: 0.35,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        );
      });
    });
  }

  /// 吸顶选集头（Figma 320:13394~13403）：选集 + 全 N 集 + 倒序胶囊，
  /// 长剧集下方再排范围 chips。高度与 delegate 的 extent 精确一致（50/88）。
  Widget _episodeHeader(BuildContext context, PlayerViewState state) {
    final hasChips = state.episodes.length > episodeGroupSize;
    return Container(
      color: widget.backgroundColor ?? AppTokens.playerPageBg,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              children: [
                Text(
                  FlutterI18n.translate(context, 'detail.episodes'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppTokens.textPrimary,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  FlutterI18n.translate(
                    context,
                    'detail.totalEpisodes',
                    translationParams: {'count': '${state.episodes.length}'},
                  ),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTokens.textTertiary,
                  ),
                ),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(15),
                  onTap: () => setState(() => _descending = !_descending),
                  child: Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: AppTokens.surface,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: AppTokens.playerLine),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _descending
                              ? Icons.arrow_downward
                              : Icons.arrow_upward,
                          size: 13,
                          color: AppTokens.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          FlutterI18n.translate(
                            context,
                            _descending ? 'player.sortAsc' : 'player.sortDesc',
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppTokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (hasChips) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 28,
              child: _rangeChips(context, state.episodes.length),
            ),
          ],
        ],
      ),
    );
  }

  /// 长剧集范围 chips；点组只换显示范围并回到组首，不切播放、不重拉详情。
  Widget _rangeChips(BuildContext context, int totalCount) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var start = 0; start < totalCount; start += episodeGroupSize)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(15),
                onTap: () {
                  setState(() => _groupStart = start);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
                  });
                },
                child: Container(
                  constraints: const BoxConstraints(minWidth: 68),
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: start == _groupStart
                        ? AppTokens.playerMintSoft
                        : AppTokens.surface,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: start == _groupStart
                          ? AppTokens.mint.primary
                          : AppTokens.playerLine,
                    ),
                  ),
                  child: Text(
                    '${start + 1} - ${episodeGroupEnd(start, totalCount)}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: start == _groupStart
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: start == _groupStart
                          ? AppTokens.brandDeep
                          : AppTokens.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(playerControllerProvider);
    final args = state.args;
    final bangumi = BangumiRef(src: args.src, url: args.bangumi);
    final history =
        ref.watch(bangumiHistoryProvider(bangumi)).value ?? const [];
    final progressMap = episodeProgressFor(history, state.episodes);
    final episodeTitle = ref
        .read(playerControllerProvider.notifier)
        .currentEpisodeTitle;
    final currentIndex = state.currentEpIndex;
    final showSig = '${args.src}|${args.bangumi}';
    if (_showSig != showSig) {
      _showSig = showSig;
      _didInitialAlign = false;
      _lastAligned = null;
      _didRestoreScrollCheck = false;
    }
    final currentSignature = '$showSig|$currentIndex';
    if (currentIndex >= 0 && _lastAligned != currentSignature) {
      _groupStart = episodeGroupStart(currentIndex, state.episodes.length);
    }
    if (_groupStart >= state.episodes.length && state.episodes.isNotEmpty) {
      _groupStart = episodeGroupStart(
        state.episodes.length - 1,
        state.episodes.length,
      );
    }
    final visibleEnd = episodeGroupEnd(_groupStart, state.episodes.length);
    final groupEpisodes = state.episodes.sublist(_groupStart, visibleEnd);
    final orderedEpisodes = _descending
        ? groupEpisodes.reversed.toList()
        : groupEpisodes;
    _scheduleCurrentAlignment(state);

    final source = state.displaySource;
    final subtitle = currentIndex >= 0
        ? episodeTitle.isEmpty ||
                  RegExp(r'^(第\s*\d+\s*[集话]?|\d+)$').hasMatch(episodeTitle)
              ? '第 ${currentIndex + 1} 集 · $source'
              : '$episodeTitle · $source'
        : source;

    final line =
        state.currentLineIndex >= 0 &&
            state.currentLineIndex < state.playLines.length
        ? state.playLines[state.currentLineIndex]
        : null;
    final showLineEntry = state.playLines.length > 1 && line != null;
    final lineEntry = showLineEntry
        ? _LineEntry(
            name: line.name.isEmpty
                ? '${state.currentLineIndex + 1}'
                : line.name,
          )
        : null;

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          args.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: AppTokens.textPrimary,
          ),
        ),
        if (subtitle.isNotEmpty || lineEntry != null) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: subtitle.isEmpty
                    ? const SizedBox.shrink()
                    : Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppTokens.textTertiary,
                        ),
                      ),
              ),
              if (lineEntry != null) ...[const SizedBox(width: 8), lineEntry],
            ],
          ),
        ],
      ],
    );

    return ColoredBox(
      color: widget.backgroundColor ?? AppTokens.playerPageBg,
      child: CustomScrollView(
        key: const PageStorageKey('player-portrait-body'),
        controller: _scroll,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 13, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.onCollapsePanel != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 图标 24 + 间距 8，标题/副标整体右移对齐（对应稿 x20→52 的 32 偏移）
                        IconButton(
                          key: const Key('tablet-collapse-panel'),
                          tooltip: FlutterI18n.translate(
                            context,
                            'player.landscapeFullscreen',
                          ),
                          onPressed: widget.onCollapsePanel,
                          iconSize: 24,
                          color: AppTokens.textPrimary,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 24,
                            height: 24,
                          ),
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.last_page),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: titleBlock),
                      ],
                    )
                  else
                    titleBlock,
                  const SizedBox(height: 8),
                  BangumiActionBar(
                    bangumi: bangumi,
                    detail: BangumiDetail(
                      title: args.title,
                      cover: state.cover,
                      description: state.description,
                      episodes: state.episodes,
                    ),
                    currentEpisodeTitle: episodeTitle.isEmpty
                        ? '第 ${currentIndex + 1} 集'
                        : episodeTitle,
                    onBatchDownload: () =>
                        showPlayerBatchDownloadSheet(context),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Divider(height: 1, color: AppTokens.divider),
                  ),
                  Text(
                    FlutterI18n.translate(context, 'player.synopsis'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppTokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  DescriptionBlock(text: state.description),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Divider(height: 1, color: AppTokens.playerLine),
                  ),
                ],
              ),
            ),
          ),
          if (state.episodes.isEmpty && state.detailFailed)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => unawaited(
                      ref
                          .read(playerControllerProvider.notifier)
                          .retryLoadDetail(),
                    ),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text(
                      FlutterI18n.translate(
                        context,
                        'player.episodeLoadFailed',
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (state.episodes.isNotEmpty)
            SliverPersistentHeader(
              pinned: true,
              delegate: StickyEpisodeHeaderDelegate(
                extent: state.episodes.length > episodeGroupSize ? 88 : 50,
                child: _episodeHeader(context, state),
              ),
            ),
          if (state.episodes.isNotEmpty) ...[
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverEpisodeGrid(
                package: args.src,
                titles: [for (final e in orderedEpisodes) e.title],
                urls: [for (final e in orderedEpisodes) e.url],
                currentIndex:
                    currentIndex >= _groupStart && currentIndex < visibleEnd
                    ? orderedEpisodes.indexWhere(
                        (e) => e.url == state.episodes[currentIndex].url,
                      )
                    : -1,
                currentCellKey: _currentRowKey,
                progressOf: (i) => progressMap[orderedEpisodes[i].url] ?? 0,
                onTap: (i) => unawaited(
                  ref
                      .read(playerControllerProvider.notifier)
                      .switchEpisode(orderedEpisodes[i].url),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 3,
                      decoration: BoxDecoration(
                        color: AppTokens.mint.primary,
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      FlutterI18n.translate(context, 'player.legendWatched'),
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Icon(
                      Icons.download_outlined,
                      size: 12,
                      color: AppTokens.textTertiary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      FlutterI18n.translate(context, 'player.legendDownloaded'),
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      FlutterI18n.translate(context, 'player.epGridHint'),
                      style: const TextStyle(
                        fontSize: 10,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 播放线路入口（Figma 320:13366）：副标题行右侧浅绿胶囊「线路：秒播 ›」。
class _LineEntry extends StatelessWidget {
  const _LineEntry({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final label = FlutterI18n.translate(
      context,
      'player.lineEntry',
      translationParams: {'name': name},
    );
    final text = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppTokens.brandDeep,
            ),
          ),
        ),
        const SizedBox(width: 2),
        const Icon(Icons.chevron_right, size: 14, color: AppTokens.brandDeep),
      ],
    );
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () => showPlayerLineSheet(context),
        child: Container(
          height: 26,
          constraints: const BoxConstraints(maxWidth: 220),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: AppTokens.licenseMintTile,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Center(widthFactor: 1, child: text),
        ),
      ),
    );
  }
}
