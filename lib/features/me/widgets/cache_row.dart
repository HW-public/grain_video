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
  });

  final CacheItem item;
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
                      if (item.index == cacheHistoryIndex) ...[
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
