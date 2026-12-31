import 'package:grain_video/extension/delisted_plugin.dart';
import 'package:grain_video/extension/plugin_release.dart';

/// 插件清单解析结果：可安装/更新的发布记录 + 已下架记录。
class PluginManifest {
  const PluginManifest({this.releases = const [], this.delisted = const []});

  final List<PluginRelease> releases;

  /// 已下架插件（宿主据此在扩展管理里标「已下架」并允许卸载）。
  final List<DelistedPlugin> delisted;

  /// 清单 JSON 解析：`plugins` 必填且为数组，`delisted` 可选
  /// （旧清单/旧版本没有该字段时为空表，绝不能把已装插件误判为下架）。
  static PluginManifest? fromJson(Object? json) {
    if (json is! Map || json['plugins'] is! List) return null;
    final releases = <PluginRelease>[];
    for (final e in json['plugins'] as List) {
      final r = PluginRelease.fromJson(e);
      if (r != null) releases.add(r);
    }
    final delisted = <DelistedPlugin>[];
    final rawDelisted = json['delisted'];
    if (rawDelisted is List) {
      for (final e in rawDelisted) {
        final d = DelistedPlugin.fromJson(e);
        if (d != null) delisted.add(d);
      }
    }
    return PluginManifest(releases: releases, delisted: delisted);
  }
}
