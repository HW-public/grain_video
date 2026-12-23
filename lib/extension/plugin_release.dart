import 'package:grain_video/extension/plugin_manager.dart';

/// 清单中的一条插件发布记录。
class PluginRelease {
  const PluginRelease({
    required this.package,
    required this.name,
    required this.version,
    required this.file,
    required this.url,
    required this.sha256,
    required this.signature,
    this.site = '',
    this.impl = '',
    this.icon = '',
  });

  static PluginRelease? fromJson(Object? json) {
    if (json is! Map) return null;
    String s(String k) => json[k] is String ? json[k] as String : '';
    final pkg = s('package');
    final file = s('file');
    final url = s('url');
    final version = s('version');
    final sha = s('sha256');
    final sig = s('signature');
    if (pkg.isEmpty ||
        file.isEmpty ||
        url.isEmpty ||
        version.isEmpty ||
        sha.isEmpty ||
        sig.isEmpty ||
        !PluginManager.isSafeFileName(file)) {
      return null;
    }
    return PluginRelease(
      package: pkg,
      name: s('name'),
      version: version,
      file: file,
      url: url,
      sha256: sha.toLowerCase(),
      signature: sig.toLowerCase(),
      site: s('site'),
      impl: s('impl'),
      icon: s('icon'),
    );
  }

  final String package;
  final String name;
  final String version;
  final String file;
  final String url;
  final String sha256;
  final String signature;

  /// 内容源站点（如 `360zy.com`）；同站点可有多语言实现。
  final String site;

  /// 实现语言标识（如 `rust` / `ts`）。
  final String impl;

  /// 插件图标在线地址（插件 metadata 声明，可为空）。
  final String icon;

  @override
  String toString() => 'PluginRelease($package $version)';
}
