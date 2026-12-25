import 'package:material_ui/material_ui.dart';
import 'package:flutter_i18n/flutter_i18n.dart';

import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/cache/app_image_cache.dart';
import 'package:grain_video/features/me/widgets/cache_check_painter.dart';
import 'package:grain_video/features/me/widgets/cache_item.dart';

class CacheRow extends StatelessWidget {
  const CacheRow({
    super.key,
    required this.item,
    required this.maxCategoryBytes,
    required this.trackColor,
    required this.checked,
    required this.onChanged,
    this.landscape = false,
  });

  final CacheItem item;
  final int maxCategoryBytes;
  final Color trackColor;
  final bool checked;
  final ValueChanged<bool>? onChanged;
  final bool landscape;

  @override
  Widget build(BuildContext context) {
    final bytes = item.bytes;
    final content = SizedBox(
      height: landscape ? 76 : 64,
      child: Padding(
        padding: EdgeInsets.only(
          left: landscape ? 22 : 12,
          right: landscape ? 22 : 14,
        ),
        child: Row(
          children: [
            Container(
              width: landscape ? 44 : 40,
              height: landscape ? 44 : 40,
              decoration: BoxDecoration(
                color: item.tileColor,
                borderRadius: BorderRadius.circular(landscape ? 12 : 11),
              ),
              child: Icon(item.icon, size: 20, color: item.iconColor),
            ),
            SizedBox(width: landscape ? 14 : 12),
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
                          style: TextStyle(
                            fontSize: landscape ? 14.5 : 13,
                            height: 18 / 14.5,
                            fontWeight: FontWeight.w600,
                            color: AppTokens.textPrimary,
                          ),
                        ),
                      ),
                      if (item.index == cacheHistoryIndex) ...[
                        const SizedBox(width: 6),
                        Container(
                          height: 20,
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
                  SizedBox(height: landscape ? 6 : 5),
                  Text(
                    FlutterI18n.translate(context, item.descKey),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: landscape ? 12.5 : 10.5,
                      height: 15 / 12.5,
                      color: AppTokens.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: landscape ? 150 : 84,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    formatBytes(bytes),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: landscape ? 14 : 12,
                      height: 17 / 14,
                      fontWeight: FontWeight.w600,
                      color: AppTokens.textPrimary,
                    ),
                  ),
                  SizedBox(height: landscape ? 10 : 9),
                  SizedBox(
                    width: double.infinity,
                    height: landscape ? 6 : 4,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: bytes <= 0 ? 0 : bytes / maxCategoryBytes,
                        minHeight: landscape ? 6 : 4,
                        backgroundColor: trackColor,
                        valueColor: AlwaysStoppedAnimation(item.color),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Semantics(
              label: FlutterI18n.translate(context, item.titleKey),
              checked: checked,
              child: SizedBox(
                width: 22,
                height: 22,
                child: CustomPaint(
                  painter: CacheCheckPainter(checked: checked),
                ),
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
