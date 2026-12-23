/// 条目参数：插件包名（src）+ 条目 url。
/// 收藏/追番状态与动作都以它为 family key。
class BangumiRef {
  const BangumiRef({required this.src, required this.url});

  final String src;
  final String url;

  @override
  bool operator ==(Object other) =>
      other is BangumiRef && other.src == src && other.url == url;

  @override
  int get hashCode => Object.hash(src, url);
}
