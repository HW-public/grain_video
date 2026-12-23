import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/cache/app_image_cache.dart';

class CacheSmartCard extends StatelessWidget {
  const CacheSmartCard({
    super.key,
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
