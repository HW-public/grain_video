import 'dart:convert';

import 'package:grain_video/extension/stream_resolve.dart';

/// 播放流：watch 结果 `{"url","headers"?,"network"?}`。
class StreamInfo {
  const StreamInfo({
    required this.url,
    this.headers = const {},
    this.resolve = StreamResolve.trusted,
    this.hosts = const {},
    this.hasNetwork = false,
  });

  static StreamInfo? parse(String raw) {
    Object? json;
    try {
      json = jsonDecode(raw);
    } catch (_) {
      return null;
    }
    if (json is! Map) return null;
    final url = json['url'];
    if (url is! String || url.isEmpty) return null;
    final headers = <String, String>{};
    final rawHeaders = json['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        if (k is String && v is String) headers[k] = v;
      });
    }
    // network 为可选字段：缺失/类型不符一律回落默认值，保证老插件与
    // 老宿主双向兼容（宿主不认识就忽略，插件不返回就走 trusted）。
    var resolve = StreamResolve.trusted;
    final hosts = <String, List<String>>{};
    final rawNetwork = json['network'];
    // 只有插件真的返回了 network 对象才算「声明过」，用于验收日志；
    // 老插件不返回时保持 false，日志里也就不会出现这一行。
    final hasNetwork = rawNetwork is Map;
    if (rawNetwork is Map) {
      resolve = StreamResolve.parse(rawNetwork['resolve']);
      final rawHosts = rawNetwork['hosts'];
      if (rawHosts is Map) {
        rawHosts.forEach((k, v) {
          if (k is! String || k.isEmpty) return;
          if (v is! List) return;
          final ips = <String>[];
          for (final item in v) {
            if (item is String && item.isNotEmpty) ips.add(item);
          }
          if (ips.isNotEmpty) hosts[k] = ips;
        });
      }
    }
    return StreamInfo(
      url: url,
      headers: headers,
      resolve: resolve,
      hosts: hosts,
      hasNetwork: hasNetwork,
    );
  }

  /// 播放直链（m3u8/mp4/dash）。
  final String url;

  /// 播放所需请求头（UA/Referer 等），注入 media_kit Player。
  final Map<String, String> headers;

  /// 节点解析策略，默认 [StreamResolve.trusted]。
  final StreamResolve resolve;

  /// 扩展声明的可用 IP（域名 → IPv4 列表）。宿主须 TLS 验证后才采用。
  final Map<String, List<String>> hosts;

  /// 插件是否显式返回了 `network` 对象（验收日志用；不影响行为）。
  final bool hasNetwork;

  /// 当前播放域名对应的扩展声明 IP（未声明时为空）。
  List<String> get declaredHosts {
    final host = Uri.tryParse(url)?.host ?? '';
    return hosts[host] ?? const [];
  }

  @override
  String toString() => 'StreamInfo($url, resolve=${resolve.name})';
}
