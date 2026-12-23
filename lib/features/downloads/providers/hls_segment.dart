import 'dart:typed_data';

/// HLS 分段的解析态：URL + 生效密钥（null=明文段）。
class HlsSegment {
  const HlsSegment({required this.url, this.keyUri, this.iv});

  final String url;
  final String? keyUri;
  final Uint8List? iv;
}
