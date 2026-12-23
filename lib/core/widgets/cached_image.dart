import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/cache/app_image_cache.dart';
import 'package:grain_video/core/services/app_logger.dart';
import 'package:grain_video/core/constants/log_tags.dart';

/// 带磁盘缓存的网络图（cached_network_image 封装）：
/// 命中即秒显，未命中/失败时显示统一占位（surfaceAlt 底 + 图标）。
///
/// 规格与原裸 Image.network 一致：cover 填充、圆角由调用方 ClipRRect 控制。
class CachedImage extends StatelessWidget {
  const CachedImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.decodeWidth,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;

  /// 解码宽度（逻辑像素），只作用于 `memCacheWidth`，不影响布局尺寸。
  /// 给「必然被模糊/放大」的背景图用：按远小于显示尺寸解码即可，
  /// 避免 2:3 竖版封面按整卡宽解码出数 MB 的位图。
  final double? decodeWidth;

  @override
  Widget build(BuildContext context) {
    // memCache* 的单位是**物理像素**（ResizeImage 默认 useLogicalSize=false）。
    // 直接传逻辑尺寸会在高 DPI 真机上按 1/DPR 解码再放大——线上封面发糊
    // 的根因。这里乘 devicePixelRatio，按屏幕实际像素解码。
    //
    // 另外只给一边尺寸：width/height 同时给会被 exact 策略解码成卡框
    // 比例（类似 BoxFit.fill），原图比例被拉伸；另一边留给原图推导。
    final dpr = MediaQuery.devicePixelRatioOf(context);
    int? toPhysical(double? logical) =>
        (logical != null && logical.isFinite && logical > 0)
        ? (logical * dpr).round()
        : null;
    final cacheWidth = toPhysical(decodeWidth ?? width);
    final cacheHeight = decodeWidth != null
        ? null
        : (cacheWidth == null ? toPhysical(height) : null);
    return CachedNetworkImage(
      cacheManager: AppImageCache.instance,
      imageUrl: url,
      width: width,
      height: height,
      fit: fit,
      // 按显示尺寸解码，省内存（未给尺寸时回退原图）。
      memCacheWidth: cacheWidth,
      memCacheHeight: cacheHeight,
      placeholder: (_, _) => const _ImagePlaceholder(),
      errorWidget: (_, _, error) {
        // 封面加载失败此前完全静默（只显示占位图），线上无从排查。
        AppLogger.w(LogTag.image, 'load failed: $url', error);
        return const _ImagePlaceholder();
      },
    );
  }
}

class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ColoredBox(
      color: cs.onSurface.withValues(alpha: 0.05),
      child: Center(
        child: Icon(
          Icons.image_outlined,
          size: 32,
          color: cs.onSurface.withValues(alpha: 0.45),
        ),
      ),
    );
  }
}
