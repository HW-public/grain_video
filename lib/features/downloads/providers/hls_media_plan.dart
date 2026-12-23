import 'package:grain_video/features/downloads/providers/hls_segment.dart';

/// 媒体清单解析结果：分段序列 + 可选 fMP4 init 段 URI（原文，未 resolve）。
class HlsMediaPlan {
  const HlsMediaPlan({required this.segments, this.mapInitUri});

  final List<HlsSegment> segments;
  final String? mapInitUri;
}
