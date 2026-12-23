/// 播放页入参（queryParams：ep/src/title/bangumi/cover/htag）。
class PlayerArgs {
  const PlayerArgs({
    this.ep = '',
    this.src = '',
    this.title = '',
    this.bangumi = '',
    this.cover = '',
    this.heroTag = '',
  });

  /// 入口卡片带来的封面（共享元素飞入用；详情加载后以 detail.cover 为准）。
  final String cover;

  /// 入口卡片的 Hero tag（为空则无飞入动画）。
  final String heroTag;

  /// 剧集 url（插件私有串，原样传给 callWatch）。
  final String ep;

  /// 插件 package。
  final String src;

  /// 条目标题。
  final String title;

  /// 条目 url。
  final String bangumi;

  /// 可取流的最小入参：src + bangumi（ep 缺省时进页自动选集）。
  bool get isEntryValid => src.isNotEmpty && bangumi.isNotEmpty;

  /// ep + src 齐备才允许发起取流。
  bool get isValid => ep.isNotEmpty && src.isNotEmpty;

  PlayerArgs copyWith({String? ep, String? title}) => PlayerArgs(
    ep: ep ?? this.ep,
    src: src,
    title: title ?? this.title,
    bangumi: bangumi,
    cover: cover,
    heroTag: heroTag,
  );
}
