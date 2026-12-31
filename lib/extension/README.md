# Extension 扩展引擎层

> WASM 插件体系——**本项目唯一插件线路**，由独立仓库
> [grain_engine](https://github.com/HW-public/grain_engine) 提供宿主运行时。
> spike 已完成（六项判决全过），本目录是其应用侧封装。

## 结构

| 文件 | 职责 |
|---|---|
| `models.dart` | `PluginInfo`、`BangumiItem`（latest/search）、`BangumiDetail`/`Episode`（detail）、`StreamInfo`（watch 直链+请求头+网络声明） |
| `plugin_manager.dart` | `PluginManager`（riverpod）：装载/卸载/导入 `.wasm` 沙箱插件与 `.json` 声明式规则源（统一 `SourceProvider`）、调用 latest/search/detail/watch、安装文件名白名单校验 |

## 宿主沙箱默认配置

`PluginEntry.load` 以 `epochInterruption: true + maxMemoryBytes: 16 MiB`
实例化：

- **epoch 中断**是唯一的死循环防线（按墙钟，预算随调用 timeout 对齐 ×1.2）：
  guest 在预算附近被 trap，不影响宿主与其他插件；
- **内存上限** 16 MiB：超出即 `memory.grow` 失败 → `SandboxError`。

不再开启 fuel 指令计量：arm64-v8a / x86_64 / armeabi-v7a 均为 wasmtime 51
（armv7 走 Pulley 解释器），epoch 全覆盖，省下约 8% 的指令计数开销。

SSRF 收窄（`allowedHosts`）对 v1 插件已由 metadata 的 `permissions.net`
自动接管；v0.2 插件按需开启 `enforceMetadata`。

## 插件目录

默认 `getApplicationSupportDirectory()/plugins/`；`PluginManager.load(dir:)`
可指向任意目录（调试用）。仅扫描 `.wasm` 与 `.json`，单个坏插件不影响其余。
安装文件名只接受纯文件名（`[A-Za-z0-9._-]` 且 `.wasm`/`.json` 后缀），
清单中的 `file` 字段在解析和安装两处都会校验，杜绝路径穿越。

导入即更新（同名覆盖），采用先写 `.tmp` → 换入 → 验证 → 失败回滚的安全替换；
在线更新设计见 [docs/plugin-update.md](../../docs/plugin-update.md)。
清单解析见 `plugin_manifest.dart`（`PluginManifest`：`plugins[]` + 可选
`delisted[]`；下架记录类型在 `delisted_plugin.dart`），下架插件在扩展管理里
标「已下架」并可卸载。

watch 返回值可选的 `network` 字段（CDN 解析策略声明，`resolve` + `hosts`）见
[docs/plugin-network-contract.md](../../docs/plugin-network-contract.md)。
宿主侧分流实现在 `lib/features/player/providers/network_routing.dart`。

## UI 层用法

```dart
final plugins = ref.watch(pluginManagerProvider);
await ref.read(pluginManagerProvider.notifier).load();
final mgr = ref.read(pluginManagerProvider.notifier);

final items = await mgr.callLatest(plugins.first, 1);      // 列表
final detail = await mgr.callDetail(plugins.first, items.first.url); // 详情+剧集
final stream = await mgr.callWatch(plugins.first, detail!.episodes.first.url);
// stream.url / stream.headers → media_kit Player.open(Media(url), httpHeaders: ...)
```

错误处理：插件逻辑/超时/沙箱错误以 `GrainException` 子类抛出
（`PluginLogicError` / `TimeoutError` / `SandboxError` / `CapabilityError`），
由调用方按 code 呈现。

## Android 状态

Windows/macOS/Linux 与 Android 均经 grain_engine 内嵌原生库零配置运行：
Android 由插件模块 `android/src/main/jniLibs/` 随包分发
arm64-v8a / armeabi-v7a / x86_64 三个 ABI（16KB 页对齐）。
