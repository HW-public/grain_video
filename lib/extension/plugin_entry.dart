import 'package:grain_engine/grain_engine.dart';

import 'package:grain_video/extension/models.dart';

/// 已装载插件条目：统一源接口 + 元数据视图。
///
/// 底层可以是 WASM 沙箱插件（[GrainPlugin]）或声明式 JSON 规则源
/// （[RuleSource]），调用方只面向引擎的 [SourceProvider]。
class PluginEntry {
  PluginEntry._({required this.provider, required this.info});

  /// 单实例线性内存上限（16 MiB，与引擎默认一致）。
  /// 插件 metadata 声明了 `maxMemoryBytes` 时引擎以声明值为准。
  static const int maxMemoryBytes = 16 << 20;

  static Future<PluginEntry> load(String path) async {
    final SourceProvider provider;
    if (path.toLowerCase().endsWith('.json')) {
      provider = await RuleSource.load(path);
    } else {
      provider = await GrainPlugin.instantiate(
        path,
        // 死循环防护由 epoch 中断（按墙钟）承担，不再开 fuel 指令计量：
        // 三个 ABI 均为 wasmtime 51（armv7 走 Pulley），epoch 全覆盖，
        // 省下 fuel 计数的约 8% 指令开销。
        epochInterruption: true,
        // 单实例线性内存上限：插件 metadata 声明时引擎自动生效，
        // 这里显式给同值兜底（未声明也不会无上限）。
        maxMemoryBytes: PluginEntry.maxMemoryBytes,
      );
    }
    return PluginEntry._(
      provider: provider,
      info: PluginInfo.fromMetadata(path, provider.metadata),
    );
  }

  final SourceProvider provider;
  final PluginInfo info;

  /// 沙箱日志环（仅 WASM 插件有；规则源返回空表）。
  List<LogEntry> get logs {
    final p = provider;
    return p is GrainPlugin ? p.logs : const [];
  }

  /// 类型过滤辅助（bangumi / manga ……）。
  bool get isBangumi => info.type == 'bangumi';
}
