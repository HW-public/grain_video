import 'package:grain_video/core/routes.dart';

/// 播放页 / 下载入队路由 query 参数键（生产方与消费方共用）。
///
/// 生产方：各入口构建跳转地址（首页/搜索/收藏/追番/历史/下载页等）；
/// 消费方：PlayerRoutes 解析、DownloadsPage 入队解析、下载管理器读取。
abstract final class RouteQueryKeys {
  /// 播放页入参。
  static const ep = 'ep';
  static const src = 'src';
  static const title = 'title';
  static const bangumi = 'bangumi';
  static const cover = 'cover';

  /// 封面 Hero tag（播放页接收后用于共享元素飞入）。
  static const htag = 'htag';

  /// 下载动作路由入参（/downloads?enqueue=1&pkg=..&ep=..）。
  static const enqueue = 'enqueue';
  static const pkg = 'pkg';
  static const eptitle = 'eptitle';
}

/// 构建播放页地址：省略空值，参数逐项 URI 编码。
String playerLocation({
  String ep = '',
  String src = '',
  String title = '',
  String bangumi = '',
  String cover = '',
  String htag = '',
}) {
  final parts = <String>[
    if (ep.isNotEmpty) '${RouteQueryKeys.ep}=${Uri.encodeComponent(ep)}',
    if (src.isNotEmpty) '${RouteQueryKeys.src}=${Uri.encodeComponent(src)}',
    if (title.isNotEmpty)
      '${RouteQueryKeys.title}=${Uri.encodeComponent(title)}',
    if (bangumi.isNotEmpty)
      '${RouteQueryKeys.bangumi}=${Uri.encodeComponent(bangumi)}',
    if (cover.isNotEmpty)
      '${RouteQueryKeys.cover}=${Uri.encodeComponent(cover)}',
    if (htag.isNotEmpty) '${RouteQueryKeys.htag}=${Uri.encodeComponent(htag)}',
  ];
  return '${AppRoutes.player}${parts.isEmpty ? '' : '?${parts.join('&')}'}';
}
