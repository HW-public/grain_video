import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:grain_video/extension/plugin_manager.dart';
import 'package:grain_video/extension/plugin_updater.dart';
import 'package:grain_video/features/extensions/providers/manifest_update_state.dart';
import 'package:grain_video/features/extensions/providers/pending_updates_notifier.dart';

/// 站点标识：优先 webSite 主机名（去 www.），回退 package。
/// 用于稳定矢量 icon 的哈希与日志分组标题。
String siteOfEntry(PluginEntry entry) {
  final web = entry.info.webSite;
  final host = Uri.tryParse(web)?.host ?? '';
  if (host.isNotEmpty) {
    return host.startsWith('www.') ? host.substring(4) : host;
  }
  final pkg = entry.info.package;
  return pkg.endsWith('.ts') ? pkg.substring(0, pkg.length - 3) : pkg;
}

/// 扩展管理动作入口：页面只调本控制器，不直接碰文件/网络。
class ExtensionsController {
  ExtensionsController(this._ref, {PluginUpdater Function()? updater})
    : _updater = updater ?? PluginUpdater.new;

  final Ref _ref;

  /// 可注入：测试用假 updater 验证并发去重，生产走真实实现。
  final PluginUpdater Function() _updater;

  PluginManager get _manager => _ref.read(pluginManagerProvider.notifier);

  /// 重新扫描安装目录。
  Future<void> reload() => _manager.load();

  /// 删除插件（释放实例并删除文件）。
  Future<void> remove(PluginEntry entry) => _manager.removePlugin(entry);

  /// 拉取清单并按已装插件筛出待更新项与下架项。
  /// 下架插件不再出现在待更新表里（即使本地版本低于旧清单）。
  Future<ManifestUpdateState> checkManifest() async {
    final manifest = await _updater().fetchManifest();
    final delistedPkgs = {for (final d in manifest.delisted) d.package};
    final pending = PluginUpdater.pendingUpdates(
      manifest.releases
          .where((r) => !delistedPkgs.contains(r.package))
          .toList(),
      _ref.read(pluginManagerProvider),
    );
    return ManifestUpdateState(
      pending: {for (final r in pending) r.package: r},
      delisted: {for (final d in manifest.delisted) d.package: d},
    );
  }

  /// 安装/更新到清单指定版本（验签 + 安全替换）。
  ///
  /// 同一包名的安装在途时复用同一个 Future：仓库卡与列表更新药丸可能被
  /// 同时点到，重复走一遍会并发写同名 `.tmp`/`.bak` 并互相覆盖。
  final Map<String, Future<PluginEntry>> _inFlight = {};

  Future<PluginEntry> install(PluginRelease release) {
    final running = _inFlight[release.package];
    if (running != null) return running;
    // 注意回调必须用块体：箭头体 `() => map.remove(k)` 会把被移除的 Future
    // 当返回值，而 whenComplete 会 await 回调的返回值 —— 等于自己等自己，
    // 安装永远不结束（真机表现为按钮永久转圈）。
    final future = _updater().installOrUpdate(_manager, release).whenComplete(
      () {
        _inFlight.remove(release.package);
      },
    );
    _inFlight[release.package] = future;
    return future;
  }
}

final extensionsControllerProvider = Provider<ExtensionsController>(
  (ref) => ExtensionsController(ref),
);

final pendingUpdatesProvider =
    NotifierProvider<PendingUpdatesNotifier, ManifestUpdateState>(
      PendingUpdatesNotifier.new,
    );

/// 扩展仓库清单（全量 release 列表 + 已下架记录），仓库页加载；
/// 安装后 invalidate 刷新状态。
///
/// 关掉 riverpod 默认自动重试（10 次指数退避约 30s+）：fetchManifest 内部
/// 已遍历完整镜像链+总预算，失败就该立刻展示错误态让用户手动重试，
/// 否则页面会静默转圈数分钟。
final repoManifestProvider = FutureProvider<PluginManifest>(
  (ref) => PluginUpdater().fetchManifest(),
  retry: (retryCount, error) => null,
);
