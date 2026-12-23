import 'dart:convert';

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
