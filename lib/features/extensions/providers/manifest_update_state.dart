import 'package:flutter/foundation.dart';

import 'package:grain_video/extension/delisted_plugin.dart';
import 'package:grain_video/extension/plugin_release.dart';

/// 清单侧状态表：可更新插件（package → release）+ 已下架插件（package → 记录）。
///
/// 两者来自同一次清单拉取，一起替换才能保证「下架后不再提示更新」。
@immutable
class ManifestUpdateState {
  const ManifestUpdateState({
    this.pending = const {},
    this.delisted = const {},
  });

  final Map<String, PluginRelease> pending;
  final Map<String, DelistedPlugin> delisted;

  @override
  bool operator ==(Object other) =>
      other is ManifestUpdateState &&
      mapEquals(pending, other.pending) &&
      mapEquals(delisted, other.delisted);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(pending.entries),
    Object.hashAllUnordered(delisted.entries),
  );
}
