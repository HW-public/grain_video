# grain_engine v1.0.0 → v1.1.0 升级评估

> 评估日期：2026-12-08。基线：`grain_video` 锁 `.engine-version = 1.0.0`；
> 引擎已发布 `v1.1.0`（tag `9684ff2`，82 个提交，产物
> `grain_engine-1.1.0.tar.gz` 12.5 MB，GitHub 直连超时、`ghfast.top` 可下）。
>
> 本文只做评估，不含代码改动。

---

## 0. 一句话结论

**升级可行，app 侧改动集中在 2 个文件、约 60 行**；真正的风险不在代码，
而在**三处「行为契约」变化**——其中两条会让现有插件静默失效，必须与插件
发布同步。

---

## 1. app 触碰引擎的全部代码面（实测 grep）

| 文件 | 触及内容 | 受影响 |
|---|---|---|
| `lib/extension/plugin_manager.dart` | `GrainPlugin.instantiate`、`GrainPlugin` 类型、`LogEntry` 再导出 | ✏️ 改 |
| `lib/extension/models.dart` | 仅 `GrainPlugin.metadata` 的注释与 `PluginInfo.fromMetadata` | ✅ 不变 |
| `lib/core/exceptions/app_exception.dart` | 注释里提到引擎，无代码依赖 | ✅ 不变 |
| `lib/core/services/proxy_service.dart` | 注释 | ✅ 不变 |
| `test/plugin_manager_test.dart` | 硬编码引擎 pdk 产物路径 | ⚠️ 本地测试路径 |

**结论：只有 `plugin_manager.dart` 一处真实 API 调用面。**

## 2. API 兼容性矩阵（逐项核对 v1.1.0 源码）

| 符号 | v1.0.0 | v1.1.0 | 结论 |
|---|---|---|---|
| `GrainPlugin.instantiate(path, ...)` | 5 个命名参数 | 16 个（新增 11 个，**全部可选带默认值**） | ✅ 源码兼容 |
| `callLatest/callSearch/callDetail/callWatch` | `{Duration? timeout}` | 同签名 | ✅ 不变 |
| `plugin.metadata` | `String` | `String` | ✅ 不变 |
| `plugin.logs` | `List<LogEntry>` | 同 | ✅ 不变 |
| `plugin.dispose()` | `void` | 同 | ✅ 不变 |
| `LogEntry` | 存在 | 存在 | ✅ 不变 |
| `GrainException` 家族 | 6 类 | 6 类 **+ `PermissionError`（新）、`CircuitOpenError`（新）** | ⚠️ 需补映射 |
| `PluginException`（兼容层） | 存在 | 存在 | ✅ 不变 |
| `ensureBundledGrainWasmNative` | 内部 | 内部（Android 裸名加载同） | ✅ 不变 |

**关键：`instantiate` 的 11 个新参数全有默认值，不传也能编译通过** ——
所以升级**不需要改代码就能编译**，这是最重要的结论。

## 3. 三处行为契约变化（真正的风险）

### 3.1 插件权限 fail-closed —— **会让现有 2/3 插件直接失联**

实测三个插件产物的 metadata（直接解析 wasm 字节）：

| 插件 | 有 `grain.metadata` section | `abiVersion` | `permissions` | 升级后 |
|---|---|---|---|---|
| `dushe3_rust` | ✅ | **1** | `net: ["https://www.dushe3.app:443"]` | ✅ 正常 |
| `360zy_ts` | ❌（走 `metadata_json` 导出） | 需再确认 | 需再确认 | ⚠️ 待验 |
| `vdm8_ts` | ❌（走 `metadata_json` 导出） | 需再确认 | 需再确认 | ⚠️ 待验 |

已确认两个 TS 插件**导出 `metadata_json`**，所以 metadata 来源没问题；
问题在于**它们的 JSON 里有没有 `abiVersion` / `permissions`**——这需要
在真机上装上去读一次（或解压 pdk 源码看），当前无法静态确定。

v1.1.0 的判定逻辑（`host_runtime.dart:415-455`）：
- metadata 为空 **且** `enforceMetadata: true` → `AbiError` 拒绝装载；
- `abiVersion >= 1` → **自动**把 `permissions` 编译成 HTTP 策略，未声明
  `permissions.net` 的插件所有 HTTP 请求被 `permission` 信封拒绝（fail-closed）；
- `abiVersion` 缺失 → 按 v0.2 处理，继承宿主策略（`enforceMetadata: false`
  时**不注入**），行为与 1.0.0 一致。

**⇒ 只要 TS 插件没声明 `abiVersion: 1`，升级后行为不变。**
**⇒ 若已声明 `abiVersion: 1` 却没写 `permissions.net`，升级即全断。**

### 3.2 armv7 消失 —— Android 包体积/ABI 需确认

- v1.0.0 的 `.deps` 里有 `armeabi-v7a`；
- v1.1.0 产物只有 `arm64-v8a` / `x86_64`，构建脚本对 armv7 退出码 2；
- app 的 `android/app/build.gradle.kts` **没有 `abiFilters`**，默认打全部 ABI。

后果：armv7 设备装上后 `libgrain_wasm_dart.so` 缺失 → `ensureBundledGrainWasmNative`
抛错 → 插件全部装载失败。**需要显式加 `abiFilters` 或确认无 armv7 用户。**

### 3.3 错误信封 v1 —— 新增两个异常类型

`PermissionError`（code `permission`）与 `CircuitOpenError`（code `circuit_open`）
是 v1.1.0 新增。app 的 `_mapGrainException`（`plugin_manager.dart:284-295`）
用 `switch` 穷举，末尾有 `_ => app.PluginRuntimeException(...)` 兜底，
**不会崩**，但会丢失语义：
- `PermissionError` 应映射成「该源无权限访问」而非笼统「扩展运行出错」；
- `CircuitOpenError`（连续 3 次 trap 熔断）应给「插件已停用，请重载」。

## 4. 建议开启的新能力（不改也能跑，但收益明显）

| 参数 | 建议值 | 理由 |
|---|---|---|
| `epochInterruption` | `true` | 按墙钟掐死死循环；fuel 只算指令数，长阻塞调用拦不住 |
| `epochTickMillis` | 默认 100 | 精度足够，开销可忽略 |
| `setGuestCallBudget` | **不在 App 侧逐次调用** | 它是同步 FFI 且要拿实例锁；同实例并发调用时会把主 isolate 卡死（真机 2026-12-13 ANR）。预算由引擎 instantiate 默认值 + `pump(timeout:)` 保证 |
| `maxMemoryBytes` | 默认 16 MiB（或按 metadata） | 防插件吃爆内存；超限是 `memory.grow` 失败 → `SandboxError` |
| `offMainIsolate` | **保持默认 true** | UI 不再被 guest 卡住（我们上轮审查的 R2-10 由引擎根治） |
| `allowedHosts` | 建议按 metadata 站点传 | 补上 R2-23 的 SSRF 白名单；v0.2 插件才需要 |

⚠️ `offMainIsolate` 默认 true 是**行为变化**：旧引擎所有 guest 调用都在同步
路径。新引擎走 frb 线程池 + `HostCallEvent` 回主 isolate。app 侧无需改动
（`callLatest` 等签名不变），但**需要真机验证**：
- MPV/播放页在插件调用期间是否更流畅（预期是）;
- `AppLogger` 的插件日志顺序是否仍然可用。

## 5. 改动清单（预估 60 行，2 个文件 + 1 个 gradle）

### 5.1 `lib/extension/plugin_manager.dart`（必需）

```dart
// PluginEntry.load —— 从 5 行扩到约 20 行
static Future<PluginEntry> load(String wasmPath) async {
  final plugin = await GrainPlugin.instantiate(
    wasmPath,
    consumeFuel: true,
    perCallFuel: PluginManager._perCallFuel,
    epochInterruption: true,        // 新增
    maxMemoryBytes: 16 << 20,       // 新增（可选，引擎默认同值）
    // allowedHosts / enforceMetadata 由 metadata 决定，此处先不传
  );
  ...
}
```

```dart
// _mapGrainException 补两条（约 8 行）
PermissionError() => app.PluginRuntimeException(
      '该源无网络权限：${e.message}', e),
CircuitOpenError() => app.PluginRuntimeException(
      '插件连续失败已停用，请重载扩展', e),
```

配套：`app_exception.dart` 若新增 `PluginPermissionException` /
`PluginCircuitOpenException` 类型（更干净），需同步 `friendlyError`
映射与 i18n 2~4 条 key。

### 5.2 `android/app/build.gradle.kts`（必需）

```kotlin
// defaultConfig 内
ndk {
    abiFilters += listOf("arm64-v8a", "x86_64")
}
```

或保留 armv7 但接受「插件不可用」——需产品决策。

### 5.3 `.engine-version` + `.deps/`（升级动作）

```bash
# 1. 改 .engine-version → 1.1.0
# 2. 拉取（GitHub 直连不可用，走 ghfast 或本地 tarball）
GRAIN_ENGINE_TARBALL=<下载的本地路径> bash tool/fetch_engine.sh
```

⚠️ 我此前在 `.deps/grain_engine` 打的两个补丁（`pump` 让出重试、
`event_wait` 缓冲诊断）会被覆盖——**这是好事**，上游已用更正确的实现
（`_hostActivity` 计数 + `HostTransfer` 投递后才删）覆盖了同问题。

### 5.4 测试（建议）

- `test/plugin_manager_test.dart` 的硬编码路径改为「引擎目录可用则跑」，路径本身不随版本变，无需改；
- 新增一条断言：`epochInterruption` 开启后，死循环插件返回 `TimeoutError`/`SandboxError` 而非挂起（可复用上游 `ac_*` 的 WAT 探针思路）；
- 真机：装 3 个插件 → 首页 latest 能拉到 → 播放 `watch` 能出直链。

## 6. 分阶段执行建议

| 阶段 | 内容 | 风险 | 回滚 |
|---|---|---|---|
| **P0** | 只升 `.deps` + `.engine-version`，**代码一行不改**，先验证「默认参数下行为不变」 | 低 | 改回 1.0.0 重拉 |
| **P1** | 加 `abiFilters`（armv7 兜底） | 低 | 还原 gradle |
| **P2** | 补 `PermissionError` / `CircuitOpenError` 映射 + i18n | 低 | 单文件回滚 |
| **P3** | 开 `epochInterruption`（**不逐次下发 call budget**，见 §4） | 中（可能让现有插件超时） | 关掉即回 |
| **P4** | 真机全链路（3 插件 + 播放 + 下载） | — | — |

**P0 是关键验证点**：如果 TS 插件没声明 `abiVersion`，P0 之后一切照旧；
如果某个插件声明了 `abiVersion: 1` 却没权限，P0 就会暴露它。

## 7. 遗留不确定项（需在 P0 真机验证时确认）

1. **两个 TS 插件的 `metadata_json` 里到底有没有 `abiVersion` / `permissions`**
   —— 静态解不出来（要先实例化才能调导出），只能在真机装载后读
   `plugin.metadata` 日志确认。
2. **Android 上 v1.1.0 的 `.so` 是否真的能加载**（`native_bootstrap` 的
   Android 分支与 1.0.0 相同，但 `.so` 是重编的）。
3. **`offMainIsolate` 默认开启后，`GrainPlugin.logs` 的时序**是否仍按
   guest 执行顺序排列（宿主回主 isolate 后记录，可能错序）。
