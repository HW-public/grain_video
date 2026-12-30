/// 封面 Hero 共享元素 tag 前缀。
///
/// 每个列表页构建跳转地址与渲染封面各写一次 tag，两处必须一致；
/// 前缀在此单点声明，改一处即全链路同步。
abstract final class HeroTagPrefixes {
  /// 「我的-收藏」`fv:{sourcePackage}:{cover}`。
  static const favorites = 'fv:';

  /// 「我的-历史」`hs:{id}`。
  static const history = 'hs:';

  /// 「下载管理」`dl:{id}`。
  static const downloads = 'dl:';

  /// 首页「继续观看」`cw:{sourcePackage}:{cover}`。
  static const continueWatching = 'cw:';

  /// 首页聚合流 `ml:{package}:{cover}`（推荐 / 电影 / 综艺共用）。
  static const latest = 'ml:';

  /// 搜索结果 `sr:{package}:{cover}`。
  static const search = 'sr:';
}
