import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/cache/app_image_cache.dart';
import 'package:grain_video/features/me/widgets/cache_donut_painter.dart';

class CacheOverviewCard extends StatelessWidget {
  const CacheOverviewCard({
    super.key,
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
                    painter: CacheDonutPainter(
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
