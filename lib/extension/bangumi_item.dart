import 'package:grain_video/extension/plugin_json.dart';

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
