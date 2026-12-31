/// 清单中已被下架的插件记录（`delisted[]`）。
///
/// 插件下架后不再出现在 `plugins[]` 里（不能安装/更新），但仍保留在清单中，
/// 让已安装旧版本的宿主能识别它并提示用户卸载。旧清单没有该字段时视为空表。
class DelistedPlugin {
  const DelistedPlugin({
    required this.package,
    this.name = '',
    this.reason = '',
  });

  static DelistedPlugin? fromJson(Object? json) {
    if (json is! Map) return null;
    String s(String k) => json[k] is String ? json[k] as String : '';
    final pkg = s('package').trim();
    if (pkg.isEmpty) return null;
    return DelistedPlugin(
      package: pkg,
      name: s('name').trim(),
      reason: s('reason').trim(),
    );
  }

  final String package;
  final String name;
  final String reason;

  @override
  String toString() => 'DelistedPlugin($package)';
}
