import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/core/cache/app_image_cache.dart';
import 'package:grain_video/core/exceptions/error_text.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/settings/palette_setting.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/update/app_updater.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';
import 'package:grain_video/data/db/watch_history_repository.dart';
import 'package:grain_video/features/me/providers/me_providers.dart';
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
  static const _imageIndex = 0;
  static const _historyIndex = 1;
  static const _logIndex = 2;
  static const _tempIndex = 3;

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

  Future<void> _cleanSelected(List<_CacheItem> items) async {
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
            await ref.read(watchHistoryRepositoryProvider).clear();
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
      _CacheItem(
        index: _imageIndex,
        titleKey: 'me.cacheImageTitle',
        descKey: 'me.cacheImageDesc',
        icon: Icons.image_outlined,
        color: AppTokens.cacheBlue,
        tileColor: AppTokens.cacheBlueTile,
        iconColor: AppTokens.cacheBlueIcon,
        bytes: imageBytes,
      ),
      _CacheItem(
        index: _historyIndex,
        titleKey: 'me.cacheHistoryTitle',
        descKey: 'me.cacheHistoryDesc',
        icon: Icons.history_rounded,
        color: palette.secondary,
        tileColor: AppTokens.cacheAmberTile,
        iconColor: AppTokens.cacheAmberIcon,
        bytes: historyBytes,
      ),
      _CacheItem(
        index: _logIndex,
        titleKey: 'me.cacheLogTitle',
        descKey: 'me.cacheLogDesc',
        icon: Icons.code_rounded,
        color: AppTokens.cachePurple,
        tileColor: AppTokens.cachePurpleTile,
        iconColor: AppTokens.cachePurpleIcon,
        bytes: logBytes,
      ),
      _CacheItem(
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
          _OverviewCard(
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
          _SmartCard(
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
                  _CacheRow(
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

class _CacheItem {
  const _CacheItem({
    required this.index,
    required this.titleKey,
    required this.descKey,
    required this.icon,
    required this.color,
    required this.tileColor,
    required this.iconColor,
    required this.bytes,
  });

  final int index;
  final String titleKey;
  final String descKey;
  final IconData icon;
  final Color color;
  final Color tileColor;
  final Color iconColor;
  final int bytes;
}

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({
    required this.totalBytes,
    required this.selectedBytes,
    required this.categoryCount,
    required this.borderColor,
    required this.trackColor,
    required this.donutTrackColor,
    required this.primary,
    required this.segments,
  });

  final int totalBytes;
  final int selectedBytes;
  final int categoryCount;
  final Color borderColor;
  final Color trackColor;
  final Color donutTrackColor;
  final Color primary;
  final List<({double share, Color color})> segments;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 156,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      padding: const EdgeInsets.fromLTRB(12, 18, 12, 18),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            height: 120,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _DonutPainter(
                      shares: segments,
                      trackColor: donutTrackColor,
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 104,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          formatBytes(totalBytes),
                          style: const TextStyle(
                            fontSize: 20,
                            height: 24 / 20,
                            fontWeight: FontWeight.w700,
                            color: AppTokens.brandDeep,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      FlutterI18n.translate(context, 'me.cacheTotal'),
                      style: const TextStyle(
                        fontSize: 11.5,
                        height: 14 / 11.5,
                        color: AppTokens.textTertiary,
                      ),
                    ),
                  ],
                ),
              ],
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
                    'me.cacheOverviewTitle',
                    translationParams: {'count': '$categoryCount'},
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 16 / 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  FlutterI18n.translate(context, 'me.cacheOverviewDesc'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    height: 15 / 11,
                    color: AppTokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      FlutterI18n.translate(context, 'me.cacheSelectedRatio'),
                      style: const TextStyle(
                        fontSize: 11,
                        height: 13 / 11,
                        fontWeight: FontWeight.w500,
                        color: AppTokens.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    Flexible(
                      child: Text(
                        FlutterI18n.translate(
                          context,
                          'me.cacheSelectedValue',
                          translationParams: {
                            'used': formatBytes(selectedBytes),
                            'total': formatBytes(totalBytes),
                          },
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          height: 13 / 10.5,
                          color: AppTokens.textTertiary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: totalBytes <= 0 ? 0 : selectedBytes / totalBytes,
                    minHeight: 8,
                    backgroundColor: trackColor,
                    valueColor: AlwaysStoppedAnimation(primary),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SmartCard extends StatelessWidget {
  const _SmartCard({
    required this.estimatedBytes,
    required this.backgroundColor,
  });

  final int estimatedBytes;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 76,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      ),
      child: Row(
        children: [
          Text(
            FlutterI18n.translate(context, 'me.cacheSmartTitle'),
            style: const TextStyle(
              fontSize: 13,
              height: 16 / 13,
              fontWeight: FontWeight.w600,
              color: AppTokens.brandDeep,
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  FlutterI18n.translate(
                    context,
                    'me.cacheSmartEstimate',
                    translationParams: {'size': formatBytes(estimatedBytes)},
                  ),
                  style: const TextStyle(
                    fontSize: 12,
                    height: 15 / 12,
                    color: AppTokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 9),
                Text(
                  FlutterI18n.translate(context, 'me.cacheSmartHint'),
                  style: const TextStyle(
                    fontSize: 10.5,
                    height: 13 / 10.5,
                    color: AppTokens.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CacheRow extends StatelessWidget {
  const _CacheRow({
    required this.item,
    required this.maxCategoryBytes,
    required this.trackColor,
    required this.checked,
    required this.onChanged,
  });

  final _CacheItem item;
  final int maxCategoryBytes;
  final Color trackColor;
  final bool checked;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final bytes = item.bytes;
    final content = SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.only(left: 12, right: 14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: item.tileColor,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(item.icon, size: 20, color: item.iconColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          FlutterI18n.translate(context, item.titleKey),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 16 / 13,
                            fontWeight: FontWeight.w600,
                            color: AppTokens.textPrimary,
                          ),
                        ),
                      ),
                      if (item.index == _CacheClearPageState._historyIndex) ...[
                        const SizedBox(width: 6),
                        Container(
                          height: 18,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppTokens.cacheAmberTile,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            FlutterI18n.translate(context, 'me.cacheKeepTag'),
                            style: const TextStyle(
                              fontSize: 10,
                              height: 12 / 10,
                              fontWeight: FontWeight.w500,
                              color: AppTokens.cacheTagText,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    FlutterI18n.translate(context, item.descKey),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      height: 13 / 10.5,
                      color: AppTokens.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 84,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    formatBytes(bytes),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 15 / 12,
                      fontWeight: FontWeight.w600,
                      color: AppTokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 9),
                  SizedBox(
                    height: 4,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2.5),
                      child: LinearProgressIndicator(
                        value: bytes <= 0 ? 0 : bytes / maxCategoryBytes,
                        minHeight: 4,
                        backgroundColor: trackColor,
                        valueColor: AlwaysStoppedAnimation(item.color),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Semantics(
              label: FlutterI18n.translate(context, item.titleKey),
              checked: checked,
              child: SizedBox(
                width: 22,
                height: 22,
                child: CustomPaint(painter: _CheckPainter(checked: checked)),
              ),
            ),
          ],
        ),
      ),
    );
    if (onChanged == null) return content;
    return InkWell(onTap: () => onChanged!(!checked), child: content);
  }
}

/// 22×22 圆形复选框：选中为品牌绿实心 + 白色对勾，未选为白底灰绿描边。
class _CheckPainter extends CustomPainter {
  const _CheckPainter({required this.checked});

  final bool checked;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    if (checked) {
      canvas.drawCircle(center, 8.7, Paint()..color = AppTokens.brandDeep);
      final path = Path()
        ..moveTo(center.dx - 3.6, center.dy + 0.2)
        ..lineTo(center.dx - 1.0, center.dy + 2.8)
        ..lineTo(center.dx + 3.8, center.dy - 2.6);
      canvas.drawPath(
        path,
        Paint()
          ..color = AppTokens.surface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    } else {
      canvas.drawCircle(center, 8.25, Paint()..color = AppTokens.surface);
      canvas.drawCircle(
        center,
        8.25,
        Paint()
          ..color = AppTokens.cacheCheckIdle
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_CheckPainter oldDelegate) =>
      oldDelegate.checked != checked;
}

/// 环形占比图画笔：按 share 依次画弧（段间留间隙），剩余留轨道色。
class _DonutPainter extends CustomPainter {
  const _DonutPainter({required this.shares, required this.trackColor});

  final List<({double share, Color color})> shares;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    const stroke = 10.0;
    final radius = (size.shortestSide - stroke) / 2 - 7;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (shares.isEmpty) return;

    var start = -math.pi / 2;
    final gap = shares.length > 1 ? 0.035 : 0.0;
    for (final segment in shares) {
      final sweep = math.max(0.0, 2 * math.pi * segment.share - gap);
      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        Paint()
          ..color = segment.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      start += 2 * math.pi * segment.share;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter oldDelegate) =>
      oldDelegate.shares != shares || oldDelegate.trackColor != trackColor;
}
