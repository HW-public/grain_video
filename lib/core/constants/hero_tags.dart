/// 封面 Hero 共享元素 tag 前缀。
///
/// 每个列表页构建跳转地址与渲染封面各写一次 tag，两处必须一致；
/// 前缀在此单点声明，改一处即全链路同步。
abstract final class HeroTagPrefixes {
  /// 「我的-收藏」`fv:{sourcePackage}:{cover}`。
  static const favorites = 'fv:';

  /// 「我的-追番」`fo:{sourcePackage}:{cover}`。
  static const follows = 'fo:';

  /// 「我的-历史」`hs:{id}`。
  static const history = 'hs:';

  /// 「下载管理」`dl:{id}`。
  static const downloads = 'dl:';

  /// 首页「继续观看」`cw:{sourcePackage}:{cover}`。
  static const continueWatching = 'cw:';

  /// 首页「最新」`ml:{package}:{cover}`。
  static const latest = 'ml:';

  /// 搜索结果 `sr:{package}:{cover}`。
  static const search = 'sr:';

  /// 源主页 `sp:{package}:{cover}`。
  static const source = 'sp:';
}
