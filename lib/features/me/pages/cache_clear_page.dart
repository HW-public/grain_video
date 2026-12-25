import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:grain_video/core/cache/app_image_cache.dart';
import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/core/layout/breakpoints.dart';
import 'package:grain_video/core/routes.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/settings/palette_setting.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/features/me/providers/me_providers.dart';
import 'package:grain_video/features/me/widgets/cache_donut_painter.dart';
import 'package:grain_video/features/me/widgets/cache_item.dart';
import 'package:grain_video/features/me/widgets/cache_overview_card.dart';
import 'package:grain_video/features/me/widgets/cache_row.dart';
import 'package:grain_video/features/me/widgets/cache_smart_card.dart';
import 'package:grain_video/core/constants/log_tags.dart';

/// 设置-缓存清理（Figma 320:11802）：
/// 环形总量卡（含已选占比条）→ 智能清理建议 → 4 类可勾选明细
/// → 底部「已选汇总 + 清理所选缓存」浮卡。
/// 封面缓存 / 运行日志 / 安装包与临时残留 / 观看历史记录接真实统计；
/// 智能清理只勾选磁盘缓存，观看历史默认保留，
/// 手动勾选后需二次确认才会清空数据库记录。
class CacheClearPage extends ConsumerStatefulWidget {
  const CacheClearPage({super.key});

  @override
  ConsumerState<CacheClearPage> createState() => _CacheClearPageState();
}

class _CacheClearPageState extends ConsumerState<CacheClearPage> {
  static const _imageIndex = cacheImageIndex;
  static const _historyIndex = cacheHistoryIndex;
  static const _logIndex = cacheLogIndex;
  static const _tempIndex = cacheTempIndex;

  final Set<int> _selected = {};
  bool _selectionTouched = false;
  bool _cleaning = false;

  void _applySmartSelection(List<({int index, int bytes})> measured) {
    _selected
      ..clear()
      ..addAll([
        for (final e in measured)
          if (e.bytes > 0) e.index,
      ]);
  }

  Future<void> _cleanSelected(List<CacheItem> items) async {
    if (_cleaning || _selected.isEmpty) return;
    final cleanHistory = _selected.contains(_historyIndex);
    if (cleanHistory) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            FlutterI18n.translate(ctx, 'me.cacheHistoryConfirmTitle'),
          ),
          content: Text(
            FlutterI18n.translate(ctx, 'me.cacheHistoryConfirmHint'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(FlutterI18n.translate(ctx, 'common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(FlutterI18n.translate(ctx, 'common.confirm')),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _cleaning = true);
    try {
      for (final item in items) {
        if (!_selected.contains(item.index)) continue;
        switch (item.index) {
          case _imageIndex:
            await AppImageCache.clear();
          case _historyIndex:
            await ref.read(watchHistoryListProvider.notifier).clearAll();
          case _logIndex:
            await AppLogger.clear();
          case _tempIndex:
            await AppUpdater.clearTempCache();
        }
      }
      ref
        ..invalidate(imageCacheSizeProvider)
        ..invalidate(logCacheSizeProvider)
        ..invalidate(tempCacheSizeProvider);
      if (cleanHistory) {
        ref
          ..invalidate(historyCacheSizeProvider)
          ..invalidate(watchHistoryListProvider);
      }
      _selectionTouched = false;
      _applySmartSelection(const []);
      if (!mounted) return;
      showAppToast(
        context,
        FlutterI18n.translate(context, 'me.cacheCleared'),
        icon: Icons.check_circle_outline,
      );
    } on Object catch (e) {
      AppLogger.w(LogTag.me, 'clear cache failed', e);
      if (!mounted) return;
      showAppToast(
        context,
        friendlyError(context, e),
        icon: Icons.error_outline,
      );
    } finally {
      if (mounted) setState(() => _cleaning = false);
    }
  }

  static bool _isTabletLandscape(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return MediaQuery.orientationOf(context) == Orientation.landscape &&
        !Breakpoints.isHandset(size) &&
        Breakpoints.fromWidth(size.width) == WindowSizeClass.expanded;
  }

  Widget _buildLandscapeLeftCard({
    required int total,
    required int selectedMeasured,
    required int categoryCount,
    required List<({double share, Color color})> segments,
    required Color cardBorder,
    required Color barTrack,
    required Color donutTrack,
    required Color primary,
    required List<CacheItem> items,
  }) {
    final totalSafe = total <= 0 ? 1 : total;
    final keptBytes = (total - selectedMeasured).clamp(0, total).toInt();
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cardBorder),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 23, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                FlutterI18n.translate(context, 'me.cacheOverviewShort'),
                style: const TextStyle(
                  fontSize: 14,
                  height: 17 / 14,
                  fontWeight: FontWeight.w600,
                  color: AppTokens.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                FlutterI18n.translate(
                  context,
                  'me.cacheCategoryTag',
                  translationParams: {'count': '$categoryCount'},
                ),
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTokens.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Center(
            child: SizedBox(
              width: 112,
              height: 112,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: CacheDonutPainter(
                        shares: segments,
                        trackColor: donutTrack,
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        formatBytes(total),
                        style: const TextStyle(
                          fontSize: 16,
                          height: 20 / 16,
                          fontWeight: FontWeight.w700,
                          color: AppTokens.brandDeep,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        FlutterI18n.translate(context, 'me.cacheTotal'),
                        style: const TextStyle(
                          fontSize: 11,
                          height: 14 / 11,
                          color: AppTokens.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _LandscapeStatBox(
                  backgroundColor: AppTokens.cacheBarTrack,
                  value: FlutterI18n.translate(
                    context,
                    'me.cacheItemUnit',
                    translationParams: {'count': '${_selected.length}'},
                  ),
                  label: FlutterI18n.translate(
                    context,
                    'me.cacheSelectedItemsLabel',
                  ),
                  valueColor: AppTokens.textPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _LandscapeStatBox(
                  backgroundColor: AppTokens.cacheMintSoft,
                  value: formatBytes(selectedMeasured),
                  label: FlutterI18n.translate(context, 'me.cacheReleaseLabel'),
                  valueColor: AppTokens.brandDeep,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, thickness: 1, color: cardBorder),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                FlutterI18n.translate(context, 'me.cacheSelectedRatio'),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: AppTokens.textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                FlutterI18n.translate(
                  context,
                  'me.cacheSelectedValue',
                  translationParams: {
                    'used': formatBytes(selectedMeasured),
                    'total': formatBytes(total),
                  },
                ),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTokens.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (selectedMeasured / totalSafe).clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: barTrack,
              valueColor: AlwaysStoppedAnimation(primary),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: primary,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                FlutterI18n.translate(
                  context,
                  'me.cacheLegendSelected',
                  translationParams: {'size': formatBytes(selectedMeasured)},
                ),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTokens.textSecondary,
                ),
              ),
              const SizedBox(width: 20),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: cardBorder,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                FlutterI18n.translate(
                  context,
                  'me.cacheLegendKept',
                  translationParams: {'size': formatBytes(keptBytes)},
                ),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTokens.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: AppTokens.cacheMintSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  FlutterI18n.translate(context, 'me.cacheSmartTitle'),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.brandDeep,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  FlutterI18n.translate(context, 'me.cacheOverviewDesc'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    height: 14 / 11,
                    color: AppTokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Divider(height: 1, thickness: 1, color: cardBorder),
          const SizedBox(height: 10),
          Text(
            FlutterI18n.translate(
              context,
              'me.cacheSummaryLine',
              translationParams: {
                'count': '${_selected.length}',
                'size': formatBytes(selectedMeasured),
              },
            ),
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: AppTokens.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 40,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: AppTokens.textPrimary,
                disabledBackgroundColor: primary.withValues(alpha: 0.45),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _selected.isEmpty || _cleaning
                  ? null
                  : () => _cleanSelected(items),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.delete_outline_rounded, size: 16),
                  const SizedBox(width: 6),
                  Text(
                    FlutterI18n.translate(context, 'me.cacheCleanSelected'),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLandscapeRightColumn({
    required List<CacheItem> items,
    required int total,
    required int maxCategoryBytes,
    required int downloadBytes,
    required Color cardBorder,
    required Color barTrack,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              FlutterI18n.translate(context, 'me.cacheDetailTitle'),
              style: const TextStyle(
                fontSize: 14,
                height: 17 / 14,
                fontWeight: FontWeight.w600,
                color: AppTokens.textPrimary,
              ),
            ),
            const Spacer(),
            Text(
              FlutterI18n.translate(
                context,
                'me.cacheDetailCount',
                translationParams: {
                  'count': '${items.length}',
                  'size': formatBytes(total),
                },
              ),
              style: const TextStyle(
                fontSize: 12,
                color: AppTokens.textTertiary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cardBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: 22,
                    endIndent: 22,
                    color: cardBorder,
                  ),
                CacheRow(
                  item: items[i],
                  maxCategoryBytes: maxCategoryBytes,
                  trackColor: barTrack,
                  landscape: true,
                  checked: _selected.contains(items[i].index),
                  onChanged: (v) => setState(() {
                    _selectionTouched = true;
                    if (v) {
                      _selected.add(items[i].index);
                    } else {
                      _selected.remove(items[i].index);
                    }
                  }),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(
                Icons.shield_outlined,
                size: 15,
                color: AppTokens.textTertiary,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                FlutterI18n.translate(context, 'me.cacheSafeNote'),
                style: const TextStyle(
                  fontSize: 11.5,
                  height: 15 / 11.5,
                  color: AppTokens.textTertiary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Material(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => context.push(AppRoutes.downloads),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: cardBorder),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppTokens.cacheBarTrack,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.download_outlined,
                      size: 20,
                      color: AppTokens.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          FlutterI18n.translate(
                            context,
                            'me.cacheOfflineTitle',
                            translationParams: {
                              'size': formatBytes(downloadBytes),
                            },
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppTokens.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          FlutterI18n.translate(context, 'me.cacheOfflineSub'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTokens.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    FlutterI18n.translate(context, 'me.cacheManageDownloads'),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppTokens.brandDeep,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = ref.watch(paletteProvider);
    final cs = Theme.of(context).colorScheme;
    final isDark = cs.brightness == Brightness.dark;

    final imageAsync = ref.watch(imageCacheSizeProvider);
    final historyAsync = ref.watch(historyCacheSizeProvider);
    final logAsync = ref.watch(logCacheSizeProvider);
    final tempAsync = ref.watch(tempCacheSizeProvider);
    final imageBytes = imageAsync.value ?? 0;
    final historyBytes = historyAsync.value ?? 0;
    final logBytes = logAsync.value ?? 0;
    final tempBytes = tempAsync.value ?? 0;
    final hasSizeError =
        imageAsync.hasError ||
        historyAsync.hasError ||
        logAsync.hasError ||
        tempAsync.hasError;

    final measured = [
      (index: _imageIndex, bytes: imageBytes),
      (index: _logIndex, bytes: logBytes),
      (index: _tempIndex, bytes: tempBytes),
    ];
    if (!_selectionTouched) {
      final expected = {
        for (final e in measured)
          if (e.bytes > 0) e.index,
      };
      if (_selected.length != expected.length ||
          !_selected.containsAll(expected)) {
        _applySmartSelection(measured);
      }
    }

    final items = [
      CacheItem(
        index: _imageIndex,
        titleKey: 'me.cacheImageTitle',
        descKey: 'me.cacheImageDesc',
        icon: Icons.image_outlined,
        color: AppTokens.cacheBlue,
        tileColor: AppTokens.cacheBlueTile,
        iconColor: AppTokens.cacheBlueIcon,
        bytes: imageBytes,
      ),
      CacheItem(
        index: _historyIndex,
        titleKey: 'me.cacheHistoryTitle',
        descKey: 'me.cacheHistoryDesc',
        icon: Icons.history_rounded,
        color: palette.secondary,
        tileColor: AppTokens.cacheAmberTile,
        iconColor: AppTokens.cacheAmberIcon,
        bytes: historyBytes,
      ),
      CacheItem(
        index: _logIndex,
        titleKey: 'me.cacheLogTitle',
        descKey: 'me.cacheLogDesc',
        icon: Icons.code_rounded,
        color: AppTokens.cachePurple,
        tileColor: AppTokens.cachePurpleTile,
        iconColor: AppTokens.cachePurpleIcon,
        bytes: logBytes,
      ),
      CacheItem(
        index: _tempIndex,
        titleKey: 'me.cacheTempTitle',
        descKey: 'me.cacheTempDesc',
        icon: Icons.bolt_rounded,
        color: AppTokens.cacheSlate,
        tileColor: AppTokens.cacheSlateTile,
        iconColor: AppTokens.cacheSlateIcon,
        bytes: tempBytes,
      ),
    ];

    final total = imageBytes + historyBytes + logBytes + tempBytes;
    final cleanableTotal = imageBytes + logBytes + tempBytes;
    final maxCategoryBytes = math.max(
      1,
      items.fold<int>(0, (m, e) => math.max(m, e.bytes)),
    );
    final selectedMeasured = items.fold<int>(
      0,
      (sum, e) => sum + (_selected.contains(e.index) ? e.bytes : 0),
    );
    final cardBorder = isDark
        ? AppTokens.darkDivider
        : AppTokens.cacheCardBorder;
    final barTrack = isDark ? AppTokens.darkDivider : AppTokens.cacheBarTrack;
    final donutTrack = isDark
        ? AppTokens.darkDivider
        : AppTokens.cacheDonutTrack;

    if (_isTabletLandscape(context)) {
      final downloadBytes = ref.watch(downloadBytesProvider).value ?? 0;
      return Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          toolbarHeight: 52,
          titleSpacing: 0,
          title: Text(
            FlutterI18n.translate(context, 'me.cacheTitle'),
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppTokens.textPrimary,
            ),
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 6, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                FlutterI18n.translate(context, 'me.cacheSubtitle'),
                style: const TextStyle(
                  fontSize: 13,
                  height: 16 / 13,
                  color: AppTokens.textTertiary,
                ),
              ),
              if (hasSizeError)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    FlutterI18n.translate(context, 'me.cacheReadFailed'),
                    style: TextStyle(fontSize: 12, color: cs.error),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 396,
                    child: _buildLandscapeLeftCard(
                      total: total,
                      selectedMeasured: selectedMeasured,
                      categoryCount: items.length,
                      segments: [
                        for (final item in items)
                          if (item.bytes > 0)
                            (share: item.bytes / total, color: item.color),
                      ],
                      cardBorder: cardBorder,
                      barTrack: barTrack,
                      donutTrack: donutTrack,
                      primary: palette.primary,
                      items: items,
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    flex: 726,
                    child: _buildLandscapeRightColumn(
                      items: items,
                      total: total,
                      maxCategoryBytes: maxCategoryBytes,
                      downloadBytes: downloadBytes,
                      cardBorder: cardBorder,
                      barTrack: barTrack,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(FlutterI18n.translate(context, 'me.cacheTitle')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.space4,
          AppTokens.space1,
          AppTokens.space4,
          AppTokens.space4,
        ),
        children: [
          Text(
            FlutterI18n.translate(context, 'me.cacheSubtitle'),
            style: const TextStyle(
              fontSize: 13,
              height: 16 / 13,
              color: AppTokens.textTertiary,
            ),
          ),
          const SizedBox(height: 20),
          if (hasSizeError)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.space2),
              child: Text(
                FlutterI18n.translate(context, 'me.cacheReadFailed'),
                style: TextStyle(fontSize: 12, color: cs.error),
              ),
            ),
          CacheOverviewCard(
            totalBytes: total,
            selectedBytes: selectedMeasured,
            categoryCount: items.length,
            borderColor: cardBorder,
            trackColor: barTrack,
            donutTrackColor: donutTrack,
            primary: palette.primary,
            segments: [
              for (final item in items)
                if (item.bytes > 0)
                  (share: item.bytes / total, color: item.color),
            ],
          ),
          const SizedBox(height: 12),
          CacheSmartCard(
            estimatedBytes: cleanableTotal,
            backgroundColor: AppTokens.cacheMintSoft,
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Text(
                FlutterI18n.translate(context, 'me.cacheDetailTitle'),
                style: const TextStyle(
                  fontSize: 14,
                  height: 17 / 14,
                  fontWeight: FontWeight.w600,
                  color: AppTokens.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                FlutterI18n.translate(
                  context,
                  'me.cacheDetailCount',
                  translationParams: {
                    'count': '${items.length}',
                    'size': formatBytes(total),
                  },
                ),
                style: const TextStyle(
                  fontSize: 12,
                  height: 15 / 12,
                  color: AppTokens.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cardBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, thickness: 1, color: cardBorder),
                  CacheRow(
                    item: items[i],
                    maxCategoryBytes: maxCategoryBytes,
                    trackColor: barTrack,
                    checked: _selected.contains(items[i].index),
                    onChanged: (v) => setState(() {
                      _selectionTouched = true;
                      if (v) {
                        _selected.add(items[i].index);
                      } else {
                        _selected.remove(items[i].index);
                      }
                    }),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.shield_outlined,
                  size: 15,
                  color: AppTokens.textTertiary,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  FlutterI18n.translate(context, 'me.cacheSafeNote'),
                  style: const TextStyle(
                    fontSize: 10.5,
                    height: 13 / 10.5,
                    color: AppTokens.textTertiary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: cardBorder),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        FlutterI18n.translate(
                          context,
                          'me.cacheSelectedSummary',
                          translationParams: {'count': '${_selected.length}'},
                        ),
                        style: const TextStyle(
                          fontSize: 10.5,
                          height: 13 / 10.5,
                          color: AppTokens.textSecondary,
                        ),
                      ),
                      Text(
                        formatBytes(selectedMeasured),
                        style: const TextStyle(
                          fontSize: 16,
                          height: 19 / 16,
                          fontWeight: FontWeight.w700,
                          color: AppTokens.brandDeep,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 172,
                  height: 40,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.primary,
                      foregroundColor: AppTokens.textPrimary,
                      disabledBackgroundColor: palette.primary.withValues(
                        alpha: 0.45,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          AppTokens.radiusButton,
                        ),
                      ),
                    ),
                    onPressed: _selected.isEmpty || _cleaning
                        ? null
                        : () => _cleanSelected(items),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.delete_outline_rounded, size: 16),
                        const SizedBox(width: 4),
                        Text(
                          FlutterI18n.translate(
                            context,
                            'me.cacheCleanSelected',
                          ),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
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

class _LandscapeStatBox extends StatelessWidget {
  const _LandscapeStatBox({
    required this.backgroundColor,
    required this.value,
    required this.label,
    required this.valueColor,
  });

  final Color backgroundColor;
  final String value;
  final String label;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              height: 17 / 14,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              height: 13 / 11,
              color: AppTokens.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}
