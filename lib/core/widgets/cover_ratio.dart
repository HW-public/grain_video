import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';

import 'package:grain_video/core/cache/app_image_cache.dart';

/// 封面宽高比解析（w/h）：ImageStream 读一次，按 URL 静态缓存。
///
/// 供 BangumiCard（按图定高）与 AdaptiveCover（比例失配时模糊铺底）共用，
/// 同一 URL 全 App 只解析一次；解析完成前调用方自行回退默认比例。
abstract final class CoverRatio {
  static const _maxEntries = 256;

  /// 宽高比钳制范围：超出区间（超长竖图/超宽横幅）按边界比例渲染，
  /// 由 AdaptiveCover 的模糊铺底兜底，避免卡片高度失控。
  static const double minRatio = 0.5;
  static const double maxRatio = 2.0;

  static final Map<String, double> _cache = {};

  /// 已解析的比例；未解析返回 null。
  static double? of(String url) => _cache[url];

  /// 解析比例（命中缓存直接回调）；失败静默不回调。
  static void resolve(String url, void Function(double ratio) onResolved) {
    if (url.isEmpty) return;
    final cached = _cache[url];
    if (cached != null) {
      onResolved(cached);
      return;
    }
    // 只为测比例：按 64px 解码（K-08）——整图解码一张 1080p 竖版海报要
    // 解出数 MB 位图，仅取宽高比纯属浪费。小图采样对比例精度无影响，
    // 且不占 AppImageCache 的「整图」key（resized_w64_ 前缀）。
    final provider = ResizeImage(
      CachedNetworkImageProvider(url, cacheManager: AppImageCache.instance),
      width: 64,
    );
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      final ratio = info.image.width / info.image.height;
      if (_cache.length >= _maxEntries) {
        _cache.remove(_cache.keys.first);
      }
      _cache[url] = ratio;
      onResolved(ratio);
      stream.removeListener(listener);
    }, onError: (_, _) => stream.removeListener(listener));
    stream.addListener(listener);
  }

  /// 钳制到可渲染区间。
  static double clamp(double ratio) => ratio.clamp(minRatio, maxRatio);
}
