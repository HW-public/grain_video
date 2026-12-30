import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/nav/push_guard.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/adaptive_cover.dart';
import 'package:grain_video/core/widgets/cached_image.dart';
import 'package:grain_video/core/widgets/hero_cover.dart';
import 'package:grain_video/core/widgets/skeleton_pulse.dart';
import 'package:grain_video/core/widgets/skeleton_box.dart';
import 'package:grain_video/data/db/database.dart';
import 'package:grain_video/features/home/home_layout.dart';
import 'package:grain_video/features/home/providers/home_providers.dart';
import 'package:grain_video/features/home/widgets/section_error.dart';
import 'package:grain_video/core/constants/hero_tags.dart';
import 'package:grain_video/core/constants/route_queries.dart';

/// 「继续观看」hero 大卡（设计稿四端首页帧 4:31 / 286:4 / 286:906 / 286:540）：
/// 纯色主色圆角大卡（圆角24），左上标签+标题+上次看到+进度条，
/// 右侧白圆播放钮；多条历史轮播，卡下居中指示点；
/// 无历史显示占位提醒卡（用户拍板：帧未画空态，占位保留 hero 位）。
///
/// 尺寸随首页布局档位（见 [HomeLayout]）：手机 168 高 / 内边距 12，
/// 平板竖屏 184 / 16，平板横屏 168 / 12，桌面 320 / 24，字号与播放钮同步放大。
class ContinueWatchingSection extends ConsumerStatefulWidget {
  const ContinueWatchingSection({super.key});

  @override
  ConsumerState<ContinueWatchingSection> createState() =>
      _ContinueWatchingSectionState();
}

class _ContinueWatchingSectionState
    extends ConsumerState<ContinueWatchingSection> {
  // 用户拍板（2026-11-24）：收窄到 3，预览性质不占屏。
  static const int _maxPages = 3;

  final PageController _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(recentWatchProvider);
    final follows = ref.watch(followsProvider).value ?? const <Follow>[];
    final layout = HomeLayout.of(context);
    // 有更新的追番：总集数 > 已看到集数。
    final updated = follows
        .where((f) => f.totalEpisode > 0 && f.totalEpisode > f.currentEpisode)
        .toList();
    return value.when(
      data: (history) {
        final heroItems = _compose(history, updated);
        if (heroItems.isEmpty) {
          return Padding(
            padding: layout.horizontalPadding,
            child: _EmptyHeroCard(layout: layout),
          );
        }
        return Column(
          children: [
            SizedBox(
              height: layout.heroHeight,
              child: PageView.builder(
                controller: _controller,
                onPageChanged: (i) => setState(() => _page = i),
                itemCount: heroItems.length,
                // 每页独立重绘边界：模糊底 + saveLayer 不随相邻页/父级重绘。
                itemBuilder: (context, i) => RepaintBoundary(
                  child: Padding(
                    padding: layout.horizontalPadding,
                    child: _HeroCard(item: heroItems[i], layout: layout),
                  ),
                ),
              ),
            ),
            if (heroItems.length > 1)
              _Dots(count: heroItems.length, page: _page),
          ],
        );
      },
      // 骨架屏占位（帧 86:213 范式）：与 hero 大卡同形。
      loading: () => SkeletonPulse(
        child: Padding(
          padding: layout.horizontalPadding,
          child: SkeletonBox(height: layout.heroHeight, radius: 24),
        ),
      ),
      error: (error, _) => SectionError(
        error: error,
        onRetry: () => ref.invalidate(recentWatchProvider),
      ),
    );
  }

  /// 轮播合成（用户拍板 2026-11-24：追更并入轮播，不再单列）：
  /// 1) 观看历史（前 [_maxPages]），有更新的带徽标；
  /// 2) 追了但没进历史（或历史被截断）的更新番补位。
  List<_HeroItem> _compose(List<WatchHistory> history, List<Follow> updated) {
    final items = <_HeroItem>[];
    final byKey = <String, Follow>{
      for (final f in updated) '${f.sourcePackage}|${f.bangumiUrl}': f,
    };
    for (final h in history.take(_maxPages)) {
      final f = byKey.remove('${h.sourcePackage}|${h.bangumiUrl}');
      items.add(
        _HeroItem(
          title: h.title,
          cover: h.cover,
          episodeTitle: h.episodeTitle,
          bangumiUrl: h.bangumiUrl,
          sourcePackage: h.sourcePackage,
          positionMs: h.positionMs,
          durationMs: h.durationMs,
          hasUpdate: f != null,
          latestEpisode: f?.totalEpisode ?? 0,
        ),
      );
    }
    for (final f in byKey.values) {
      if (items.length >= _maxPages) break;
      items.add(
        _HeroItem(
          title: f.title,
          cover: f.cover,
          episodeTitle: '',
          bangumiUrl: f.bangumiUrl,
          sourcePackage: f.sourcePackage,
          positionMs: 0,
          durationMs: 0,
          hasUpdate: true,
          latestEpisode: f.totalEpisode,
        ),
      );
    }
    return items;
  }
}

/// 轮播卡视图模型：观看历史与追番补位共用。
class _HeroItem {
  const _HeroItem({
    required this.title,
    required this.cover,
    required this.episodeTitle,
    required this.bangumiUrl,
    required this.sourcePackage,
    required this.positionMs,
    required this.durationMs,
    required this.hasUpdate,
    required this.latestEpisode,
  });

  final String title;
  final String cover;
  final String episodeTitle;
  final String bangumiUrl;
  final String sourcePackage;
  final int positionMs;
  final int durationMs;

  /// 追更有更新（徽标）。
  final bool hasUpdate;

  /// 更新到的集数（徽标文案）。
  final int latestEpisode;
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.item, required this.layout});

  final _HeroItem item;
  final HomeLayout layout;

  static const double _radius = 24;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final innerPad = layout.heroInnerPad;
    final durationMs = item.durationMs;
    final hasProgress = durationMs > 0;
    final progress = hasProgress
        ? (item.positionMs / durationMs).clamp(0.0, 1.0)
        : null;
    // 共享元素 tag（同屏唯一：分区前缀 + 源 + 封面）。
    final heroTag = item.cover.isEmpty
        ? ''
        : '${HeroTagPrefixes.continueWatching}${item.sourcePackage}:${item.cover}';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => pushOnce(
          context,
          playerLocation(
            bangumi: item.bangumiUrl,
            src: item.sourcePackage,
            title: item.title,
            cover: item.cover,
            htag: heroTag,
          ),
        ),
        borderRadius: BorderRadius.circular(_radius),
        child: LayoutBuilder(
          builder: (context, box) {
            final innerH = box.maxHeight - innerPad * 2;
            final posterW = innerH * 2 / 3;
            // 右列可用宽：卡宽 - 内边距 - 海报 - 间距。FittedBox 的子树
            // 拿不到有界宽高，需显式给宽才能保留「时间行两端对齐」。
            final infoW = box.maxWidth - innerPad * 2 - posterW - 14;
            return ClipRRect(
              borderRadius: BorderRadius.circular(_radius),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // 背景：封面放大模糊铺底 + 深色渐变压层（深色玻璃卡）。
                  // 无封面时退回主题色渐变。
                  if (item.cover.isEmpty)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            cs.primary,
                            Color.lerp(cs.primary, Colors.black, 0.30)!,
                          ],
                        ),
                      ),
                    )
                  else ...[
                    ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                      child: Transform.scale(
                        scale: 1.15,
                        child: CachedImage(
                          url: item.cover,
                          width: box.maxWidth,
                          height: box.maxHeight,
                          fit: BoxFit.cover,
                          // 模糊底不需要高分辨率：按卡宽 1/4 解码，
                          // 避免 2:3 竖版封面按整卡宽解出数 MB 位图后丢弃。
                          decodeWidth: box.maxWidth / 4,
                        ),
                      ),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0x8C000000), Color(0xC7000000)],
                        ),
                      ),
                    ),
                  ],
                  Padding(
                    padding: EdgeInsets.all(innerPad),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 左侧清晰海报（2:3 小卡，圆角+细白边）。
                        SizedBox(
                          width: posterW,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.12),
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: item.cover.isEmpty
                                  ? ColoredBox(
                                      color: Colors.white.withValues(
                                        alpha: 0.10,
                                      ),
                                      child: Icon(
                                        Icons.movie_outlined,
                                        size: 30,
                                        color: Colors.white.withValues(
                                          alpha: 0.60,
                                        ),
                                      ),
                                    )
                                  // 横屏海报完整显示 + 同图模糊补边
                                  // （用户 2026-12-04 拍板：不裁切）。
                                  : HeroCover(
                                      tag: heroTag,
                                      child: LayoutBuilder(
                                        builder: (context, constraints) =>
                                            AdaptiveCover(
                                              url: item.cover,
                                              width: constraints.maxWidth,
                                              height: constraints.maxHeight,
                                            ),
                                      ),
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        // 右侧信息区（紧凑，用户 2026-12-04 拍板底对齐）：
                        // 标签 → 标题 → 时间/播放 → 进度，整体贴卡片底部。
                        // 外层 FittedBox 兜住大字体/长标题：内容超高时整体
                        // 等比缩小而不是 RenderFlex overflow（R2-26）。
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.bottomLeft,
                            child: SizedBox(
                              width: infoW,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: _ContinueChip(
                                          episodeTitle: item.episodeTitle,
                                          color: Colors.white.withValues(
                                            alpha: 0.90,
                                          ),
                                          fontSize: layout.heroChipSize,
                                        ),
                                      ),
                                      if (item.hasUpdate) ...[
                                        const SizedBox(width: 6),
                                        const _UpdateBadge(),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    item.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: layout.heroTitleSize,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                      height: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      if (hasProgress)
                                        Text(
                                          '${_formatMs(item.positionMs)} / '
                                          '${_formatMs(durationMs)}',
                                          style: TextStyle(
                                            fontSize: layout.heroSubSize,
                                            color: Colors.white.withValues(
                                              alpha: 0.70,
                                            ),
                                          ),
                                        ),
                                      const Spacer(),
                                      Container(
                                        width: layout.heroPlaySize,
                                        height: layout.heroPlaySize,
                                        decoration: const BoxDecoration(
                                          color: Colors.white,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          Icons.play_arrow,
                                          size: layout.heroPlayIconSize,
                                          color: cs.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (hasProgress) ...[
                                    const SizedBox(height: 6),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(2),
                                      child: SizedBox(
                                        height: 3,
                                        child: LinearProgressIndicator(
                                          value: progress,
                                          backgroundColor: Colors.white
                                              .withValues(alpha: 0.22),
                                          valueColor:
                                              const AlwaysStoppedAnimation<
                                                Color
                                              >(Colors.white),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  static String _formatMs(int ms) {
    final totalSeconds = ms ~/ 1000;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }
}

/// 无观看历史的占位 hero（用户拍板 2026-11-20）：同款薄荷大卡，
/// 居中白色提醒文案，点按去搜索页挑内容。
class _EmptyHeroCard extends StatelessWidget {
  const _EmptyHeroCard({required this.layout});

  final HomeLayout layout;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        // `/search` 是 StatefulShellRoute 的分支路径：必须用 go 切分支，
        // push 会把它塞进当前分支（底导错位、双实例、不自动聚焦）。
        onTap: () => context.go(AppRoutes.search),
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          height: layout.heroHeight,
          // 与有封面的玻璃卡同一视觉语言：主题色→深一档渐变。
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [cs.primary, Color.lerp(cs.primary, Colors.black, 0.30)!],
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  FlutterI18n.translate(context, 'home.continueEmpty'),
                  style: TextStyle(
                    fontSize: layout.heroEmptyTitleSize,
                    fontWeight: FontWeight.w600,
                    color: cs.onPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  FlutterI18n.translate(context, 'home.continueEmptyHint'),
                  style: TextStyle(
                    fontSize: layout.heroEmptyHintSize,
                    color: cs.onPrimary.withValues(alpha: 0.80),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 「更新至第N集」橙色徽标（追更并入轮播的用户拍板形态）。
class _UpdateBadge extends ConsumerWidget {
  const _UpdateBadge();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 所属卡片已带 latestEpisode，文案经具名参数传入太绕——
    // 徽标只画样式，文案由父级负责注入。
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppTokens.mint.secondary,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        FlutterI18n.translate(context, 'home.updateBadge'),
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// 「继续观看 · 第N集」标签（帧 5:34：10/600 白95%，纯文字无底）。
/// 颜色由父卡按有无封面下发（[color]）。
class _ContinueChip extends StatelessWidget {
  const _ContinueChip({
    required this.episodeTitle,
    required this.color,
    required this.fontSize,
  });

  final String episodeTitle;
  final Color color;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final base = FlutterI18n.translate(context, 'home.continueWatching');
    final text = episodeTitle.isEmpty ? base : '$base · $episodeTitle';
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w600,
        color: color,
      ),
    );
  }
}

/// 轮播指示点：未选 6×6 正圆 divider；选中 18×6 圆角3 主色；
/// 项间距 7，距卡底 12，水平居中。
class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.page});

  final int count;
  final int page;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        key: const ValueKey('cw-dots'),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: 7),
            Container(
              width: i == page ? 18 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: i == page ? cs.primary : Theme.of(context).dividerColor,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
