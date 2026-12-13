import 'dart:convert';
import 'dart:isolate';

import 'package:html/parser.dart' as html_parser;

import 'package:grain_engine/grain_engine.dart';

/// 插件信息：grain.metadata 的解析视图（字段缺失时取兜底值）。
class PluginInfo {
  PluginInfo._({
    required this.sourcePath,
    required this.raw,
    required this.name,
    required this.version,
    required this.type,
    required this.package,
    required this.webSite,
    required this.lang,
    required this.nsfw,
    required this.icon,
  });

  /// 从 [GrainPlugin.metadata]（JSON 字符串）解析。
  factory PluginInfo.fromMetadata(String sourcePath, String raw) {
    Object? json;
    try {
      json = jsonDecode(raw);
    } catch (_) {
      json = null;
    }
    final m = json is Map ? json : const {};
    String s(String k) => m[k] is String ? m[k] as String : '';
    return PluginInfo._(
      sourcePath: sourcePath,
      raw: raw,
      name: s('name').isEmpty ? '未知插件' : s('name'),
      version: s('version'),
      type: s('type'),
      package: s('package'),
      webSite: s('webSite'),
      lang: s('lang'),
      nsfw: m['nsfw'] == true,
      icon: s('icon'),
    );
  }

  /// 插件 .wasm 文件路径（实例标识）。
  final String sourcePath;

  /// 原始 metadata JSON。
  final String raw;

  final String name;
  final String version;

  /// 插件类型：bangumi / manga / novel ……
  final String type;

  /// 包名（反向域名，插件唯一标识）。
  final String package;
  final String webSite;
  final String lang;
  final bool nsfw;

  /// 插件图标在线地址（metadata 声明，可为空）。
  final String icon;

  @override
  String toString() => 'PluginInfo($name $version, $package)';
}

/// 番剧条目：latest/search 返回的 JSON 数组元素
/// `{"cover","title","update","url"}` 的解析视图。
class BangumiItem {
  BangumiItem._({
    required this.cover,
    required this.title,
    required this.update,
    required this.url,
  });

  /// 解析单条 JSON 对象；缺 title/url 视为无效（返回 null）。
  /// url 必填：空 url 的卡片可点，但进播放页只会得到 missing params。
  static BangumiItem? fromJson(Object? json) {
    if (json is! Map) return null;
    final title = json['title'];
    final url = json['url'];
    if (title is! String || title.isEmpty) return null;
    if (url is! String || url.isEmpty) return null;
    return BangumiItem._(
      cover: json['cover'] is String ? json['cover'] as String : '',
      title: title,
      update: json['update'] is String ? json['update'] as String : '',
      url: url,
    );
  }

  /// 解析插件返回的 JSON 数组字符串；非 JSON/非数组视为插件异常
  /// （抛 FormatException，由 PluginManager 边界转成 PluginRuntimeException），
  /// 单个元素不合法仍跳过。纯函数，便于单测。
  static List<BangumiItem> parseList(String raw) =>
      parseJson(decodePluginJson(raw));

  /// 已解码 JSON（大响应由 [decodePluginJson] 在后台 isolate 产出）→ 条目列表。
  /// 校验与 [parseList] 完全一致，自定义对象映射始终留在当前 isolate。
  static List<BangumiItem> parseJson(Object? json) {
    if (json is! List) {
      throw FormatException(
        'plugin expected a JSON array, got ${json.runtimeType}',
      );
    }
    return json.map(fromJson).whereType<BangumiItem>().toList();
  }

  final String cover;
  final String title;
  final String update;

  /// 条目链接或插件私有 ID（detail/watch 调用参数）。
  final String url;

  @override
  String toString() => 'BangumiItem($title)';
}

/// 剧集：detail 返回的 episodes 元素 `{"title","url"}`。
/// url 为插件私有串（360zy 是直链，bili 是 `bvid|cid|page`），
/// 原样传给 [PluginManager.callWatch]。
class Episode {
  const Episode({required this.title, required this.url});

  static Episode? fromJson(Object? json) {
    if (json is! Map) return null;
    final url = json['url'];
    if (url is! String || url.isEmpty) return null;
    return Episode(
      title: json['title'] is String ? json['title'] as String : '',
      url: url,
    );
  }

  final String title;
  final String url;

  @override
  String toString() => 'Episode($title)';
}

/// 条目详情：detail 结果 `{"title","cover","description","episodes":[...]}`。
class BangumiDetail {
  const BangumiDetail({
    required this.title,
    required this.cover,
    required this.description,
    required this.episodes,
  });

  /// 解析失败（非法 JSON/非对象）抛 FormatException，由 PluginManager
  /// 边界转成 PluginRuntimeException；「确实没有选集」仍是空列表。
  static BangumiDetail? parse(String raw) {
    Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException catch (e) {
      throw FormatException(
        'plugin returned invalid detail JSON: ${e.message}',
      );
    }
    if (json is! Map) {
      throw FormatException(
        'plugin expected a detail object, got ${json.runtimeType}',
      );
    }
    final list = json['episodes'];
    return BangumiDetail(
      title: json['title'] is String ? json['title'] as String : '',
      cover: json['cover'] is String ? json['cover'] as String : '',
      // 源站简介常带 HTML 实体（&#39;）与标签（<p>/<br>），
      // 统一解码剥标签后展示（用户真机抓包 360 源 &#39; 原文显示）。
      description: json['description'] is String
          ? _sanitizeText(json['description'] as String)
          : '',
      episodes: list is List
          ? list.map(Episode.fromJson).whereType<Episode>().toList()
          : const [],
    );
  }

  final String title;
  final String cover;
  final String description;
  final List<Episode> episodes;

  @override
  String toString() => 'BangumiDetail($title, ${episodes.length} 集)';
}

/// 超过该字节数的插件响应走后台 isolate 解码（K-19：大 JSON 不占主 isolate）。
const int pluginJsonIsolateThreshold = 64 * 1024;

/// 解码插件 JSON：小响应同步；大响应在 `Isolate.run` 后台解码。
/// 只返回原始 JSON 结构，对象映射仍由当前 isolate 的 `parseJson` 完成
/// （自定义对象跨 isolate 需 deep copy，得不偿失）。
Future<Object?> decodePluginJsonAsync(String raw) async {
  if (raw.length <= pluginJsonIsolateThreshold) return decodePluginJson(raw);
  return Isolate.run(() => decodePluginJson(raw));
}

/// 解析插件 JSON（同步）：非 JSON 抛 FormatException（带插件域前缀）。
Object? decodePluginJson(String raw) {
  try {
    return jsonDecode(raw);
  } on FormatException catch (e) {
    throw FormatException('plugin returned invalid JSON: ${e.message}');
  }
}

/// HTML 实体解码 + 标签剥离（html 包解析取纯文本）。
String _sanitizeText(String raw) {
  final text = html_parser.parse(raw).documentElement?.text ?? raw;
  return text.trim();
}

/// 节点解析策略（扩展 `watch` 返回值 `network.resolve`）。
///
/// 只决定「域名如何变成连接」与「是否注入代理」；HLS 广告过滤不受它影响，
/// 见 docs/plugin-network-contract.md。
enum StreamResolve {
  /// 多源交叉验证 + TLS 实证 + 吞吐优选（默认）。
  trusted,

  /// 跳过优选，按系统 DNS 连接；仍注入代理用于分片转发。
  system,

  /// 同上且不注入任何代理。
  none;

  static StreamResolve parse(Object? raw) {
    return switch (raw) {
      'system' => StreamResolve.system,
      'none' => StreamResolve.none,
      _ => StreamResolve.trusted,
    };
  }
}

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
