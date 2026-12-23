import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'package:grain_video/core/cache/app_image_cache.dart';
import 'package:grain_video/core/widgets/cached_image.dart';

/// 插件图标：按地址格式分派解码器，缺失/失败回落到矢量图标。
///
/// Flutter 原生 Image 只认 PNG/JPEG/GIF/WebP/BMP，插件声明的是**任意**
/// 原站图标地址（实测有 PNG、favicon.ico、logo.svg）：
/// - SVG → [SvgPicture]（flutter_svg）
/// - ICO/TIFF 等 → package:image 解码后画成 Image
/// - 其余 → [CachedImage]（走既有磁盘缓存与解码尺寸控制）
///
/// 判断依据是扩展名，扩展名不可靠时退化为「先当普通图加载，失败再按
/// ICO 试一次」由 [CachedImage] 的 errorWidget 承担——这里只做已知格式分派。
class PluginIcon extends StatelessWidget {
  const PluginIcon({
    super.key,
    required this.iconUrl,
    required this.fallback,
    this.size = 40,
    this.fallbackColor,
    this.iconColor,
  });

  /// 在线图标地址；空串表示未声明。
  final String iconUrl;

  /// 无图标地址或加载失败时显示的矢量图标。
  final IconData fallback;

  final double size;

  /// 回退图标的底色（为空则只画矢量图标，无底块）。
  final Color? fallbackColor;

  /// 回退图标着色（fallbackColor 非空时通常传白色）。
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final url = iconUrl.trim();
    final fallbackIcon = Icon(fallback, size: size * 0.55, color: iconColor);

    Widget content;
    if (url.isEmpty) {
      content = Center(child: fallbackIcon);
    } else {
      content = _buildIcon(url, fallbackIcon);
    }

    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24),
        child: fallbackColor == null
            ? content
            : ColoredBox(color: fallbackColor!, child: content),
      ),
    );
  }

  Widget _buildIcon(String url, Widget fallbackIcon) {
    final ext = _extensionOf(url);
    if (ext == 'svg') {
      // SVG 也走 AppImageCache：SvgPicture.network 自带 HTTP 但不进缓存，
      // 每次重建都会重下。统一取缓存文件后用 SvgPicture.file 渲染。
      return _CachedAssetIcon(
        url: url,
        size: size,
        fallback: fallbackIcon,
        build: (file) => SvgPicture.file(file, fit: BoxFit.contain),
      );
    }
    if (_rasterExtensions.contains(ext)) {
      // PNG/JPEG/GIF/WebP：交给带磁盘缓存的 CachedImage。
      return CachedImage(url: url, width: size, height: size);
    }
    // 其余（ico/tiff/bmp/未知）：package:image 解码后显示。
    return _DecodedIcon(url: url, size: size, fallback: fallbackIcon);
  }

  static const _rasterExtensions = {'png', 'jpg', 'jpeg', 'gif', 'webp'};

  /// 取 URL 路径里的扩展名（忽略 query/hash）；无扩展名返回空串。
  static String _extensionOf(String url) {
    final uri = Uri.tryParse(url);
    final path = uri?.path ?? url;
    final dot = path.lastIndexOf('.');
    if (dot < 0 || dot == path.length - 1) return '';
    return path.substring(dot + 1).toLowerCase();
  }
}

/// 命中缓存直接返回；未命中下载并写入缓存（与封面共用同一 CacheManager）。
Future<File?> _cachedIconFile(String url) async {
  final manager = AppImageCache.instance;
  final cached = await manager.getFileFromCache(url);
  if (cached != null) return cached.file;
  final downloaded = await manager.downloadFile(url);
  return downloaded.file;
}

/// 取缓存文件后交给 [build] 渲染（SVG 等需要文件而非字节的格式）。
class _CachedAssetIcon extends StatefulWidget {
  const _CachedAssetIcon({
    required this.url,
    required this.size,
    required this.fallback,
    required this.build,
  });

  final String url;
  final double size;
  final Widget fallback;
  final Widget Function(File file) build;

  @override
  State<_CachedAssetIcon> createState() => _CachedAssetIconState();
}

class _CachedAssetIconState extends State<_CachedAssetIcon> {
  Future<File?>? _future;

  @override
  void initState() {
    super.initState();
    _future = _cachedIconFile(widget.url);
  }

  @override
  void didUpdateWidget(_CachedAssetIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _future = _cachedIconFile(widget.url);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: _future,
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file == null) return Center(child: widget.fallback);
        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: widget.build(file),
        );
      },
    );
  }
}

/// 用 package:image 解码任意格式（ICO/TIFF/BMP…）并画成位图。
///
/// 走 AppImageCache 复用同一份磁盘缓存；解码在 IO 线程池执行
/// （`compute` 的替代：这里直接 async 读文件 + 同步解码，图标本身很小）。
class _DecodedIcon extends StatefulWidget {
  const _DecodedIcon({
    required this.url,
    required this.size,
    required this.fallback,
  });

  final String url;
  final double size;
  final Widget fallback;

  @override
  State<_DecodedIcon> createState() => _DecodedIconState();
}

class _DecodedIconState extends State<_DecodedIcon> {
  Future<Uint8List?>? _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(_DecodedIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _future = _load();
  }

  Future<Uint8List?> _load() async {
    try {
      final file = await _cachedIconFile(widget.url);
      if (file == null) return null;
      final bytes = await file.readAsBytes();
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      final png = img.encodePng(decoded);
      return Uint8List.fromList(png);
    } on Object {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) return Center(child: widget.fallback);
        return Image.memory(
          bytes,
          width: widget.size,
          height: widget.size,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => Center(child: widget.fallback),
        );
      },
    );
  }
}
