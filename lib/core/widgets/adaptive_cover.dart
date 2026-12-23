import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/widgets/cached_image.dart';
import 'package:grain_video/core/widgets/cover_ratio.dart';

/// 自适应封面（卡框尺寸由调用方给定，不再硬裁掉海报主体）：
///
/// - 图片宽高比与卡框接近（±约 30%）→ 维持 cover 裁切填充；
/// - 差异大（横图进竖框 / 竖图进横框）→ 完整显示（contain），
///   空隙用同一张图放大模糊铺底 + 轻微压暗，既不裁切也不拉伸。
///
/// 比例经 [CoverRatio] 解析一次并按 URL 全局缓存；
/// 解析完成前先按 cover 渲染，无闪烁代价。
class AdaptiveCover extends StatefulWidget {
  const AdaptiveCover({
    super.key,
    required this.url,
    required this.width,
    required this.height,
  });

  final String url;
  final double width;
  final double height;

  @override
  State<AdaptiveCover> createState() => _AdaptiveCoverState();
}

class _AdaptiveCoverState extends State<AdaptiveCover> {
  double? _imageRatio;

  @override
  void initState() {
    super.initState();
    _resolveRatio();
  }

  @override
  void didUpdateWidget(AdaptiveCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _imageRatio = CoverRatio.of(widget.url);
      _resolveRatio();
    }
  }

  void _resolveRatio() {
    _imageRatio = CoverRatio.of(widget.url);
    CoverRatio.resolve(widget.url, (ratio) {
      if (mounted) setState(() => _imageRatio = ratio);
    });
  }

  /// 图片比例与卡框比例接近（比值 ∈ [0.72, 1.38]）→ 走普通 cover。
  static bool _fitsBox(double imageRatio, double boxRatio) {
    final r = imageRatio / boxRatio;
    return r >= 0.72 && r <= 1.38;
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.url;
    final plain = CachedImage(
      url: url,
      width: widget.width,
      height: widget.height,
    );
    final ratio = _imageRatio;
    if (ratio == null || _fitsBox(ratio, widget.width / widget.height)) {
      return plain;
    }
    final minSide = widget.width < widget.height ? widget.width : widget.height;
    final sigma = (minSide * 0.08).clamp(6.0, 24.0).toDouble();
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 模糊铺底：同图放大 1.2 防边缘漏底色。
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: Transform.scale(
              scale: 1.2,
              child: CachedImage(url: url, fit: BoxFit.cover),
            ),
          ),
          // 轻微压暗，突出完整前景。
          ColoredBox(color: Colors.black.withValues(alpha: 0.18)),
          // 完整图片：不裁切、不拉伸。
          CachedImage(url: url, fit: BoxFit.contain),
        ],
      ),
    );
  }
}
