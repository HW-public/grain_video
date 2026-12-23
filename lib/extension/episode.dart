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
