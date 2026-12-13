# 卡死专项审计（第三轮，2026-12-13）

5 路并行只读审计：引擎运行时/插件生命周期、网络代理与 DNS、播放器与下载、
UI/Riverpod、存储/日志/启动。目标是**卡死类**问题（永久转圈、主线程卡住、
无出口），不含一般错误处理。

**与 `docs/optimization-backlog.md`（OPT-01~35）、`docs/optimization-backlog-round2.md`
（R2-01~）互为补充，不重复。** 本轮已修复的两条列在最前作为基线。

判定：**P0** = 主线程卡死/ANR/崩溃或永久无出口；**P1** = 用户明显感知的长时间无响应；
**P2** = 特定条件下才出现或影响可接受。

---

## 已修复（本轮之前，作为基线）

### F-01 插件并发装载互相拆实例 → 原生 abort（已修 `17203c1`）
`load()` 加 `_loading` 在途 Future 去重。

### F-02 逐次下发 epoch 预算 → 主线程等实例锁 → ANR（已修 `54ab9b6`）
删除 `_applyCallBudget`；预算由引擎 instantiate 默认 30s + `pump(timeout:)` 保证。

---

## P0 必修

### K-01 插件 dispose 无在途保护，会永久卡死 worker 并耗尽 frb 线程池
- **位置**：`plugin_manager.dart:201`（installBytes 里直接 `dispose()`）、`:213-218`（removePlugin）、
  `.deps/grain_engine/lib/src/host_runtime.dart:1117-1128`（dispose）、`_pumpAsync:900-910`。
- **机制**：`dispose()` 同步取消 `_hostCallSub`。若此刻 worker 线程正阻塞在某个 guest import 上
  （等宿主 reply），那条已排队的 `HostCallEvent` 被丢弃 → `submitHostResult` 永不发生 →
  worker 永远持实例锁。此后 `asyncTakeResult` 永不返回；`_pumpAsync` 的剩余预算只在
  两次 await 之间检查，卡在 await 里就失效（30s 兜底也兜不住）。锁不释放还会耗光 frb 线程池。
- **触发**：播放/详情/首页加载中，在扩展页更新或删除**同一源**。
- **修法**：dispose 前先等待/中断在途调用（引擎侧 `_disposed` 检查 + 每个 await 套 timeout）；
  应用侧 `installBytes`/`removePlugin` 先 `await` 该实例空闲。
- **与 F-01/F-02 同源**：都是「没有在途调用保护」。

### K-02 seek 截图无超时，且持 media_kit 全局锁 → seek 后永不起播
- **位置**：`player_providers.dart:1640`（`await player.screenshot(...)`）。
- **机制**：media_kit 所有 NativePlayer 方法串行于**静态全局 Lock**；`screenshot` 走 compute
  isolate 直调 mpv，无超时无取消。`_reopenAt` 已先置 `started=false` 再 await 截图；
  一旦挂住：seek 后永不起播、冻结帧也没盖上、无错误无重试；同一把 Lock 连带阻塞
  `open/pause/stop/dispose`（与上游 #1430 竞态窗口重叠）。
- **触发**：seek 时 mpv 无可用帧或 demuxer 卡住（HLS 源常见）。
- **修法**：截图包 1s 超时，失败降级为不盖冻结帧，继续 open。

### K-03 下载正文流无超时，`_activeCount` 不归还 → 下载永久「进行中」
- **位置**：`download_manager.dart:705`（`await for (chunk in body.stream)`）、`:467`（`dio.download`）。
- **机制**：dio 的 `receiveTimeout` 只管响应头。CDN 发完头后断流/慢滴时该段 awaited 永不返回，
  `_activeCount` 不归还，并发位只剩 1，所有排队任务永久 stuck。
- **触发**：CDN 半死连接（与网络层 K-07 同源）。
- **修法**：块间空闲计时超时 + 单段重试。

### K-04 探活 `res.drain()` 无超时，30s 看门狗尚未武装
- **位置**：`player_providers.dart:1073`（`await res.drain<void>()`）、`:1040`、
  看门狗只在 `_open` 末尾挂（`:1004`）。
- **机制**：`getUrl`/`close` 各有 4s 超时，但 `drain()` 无超时。对端 200/chunked 后不结束
  响应体时永久挂，此时 30s 起播看门狗还没武装 → 永久转圈，无错误无重试。
- **触发**：m3u8 探活请求对端发完头不结束。
- **修法**：整段探活加总截止（含 drain）。

### K-05 启动页 `await AppSettings.load()` 在 3s 兜底之外
- **位置**：`main.dart:72`（还有桌面 `:67` `windowManager.ensureInitialized()`）。
- **机制**：`Future.any(3s)` 只包住 preload；`AppSettings.load()`（shared_preferences 平台通道）
  在它**之前**且无超时。通道无响应时启动页永久钉死。
- **修法**：两者加超时，或移进被 3s 兜底的 `Future.wait`。

### K-06 引擎：`_directView` 为空时回退同步 `memory.view`
- **位置**：`host_runtime.dart:990-993`（`readBytes`）、`:1158-1162`。
- **机制**：`event.memoryPtr <= 0`（文档明示 0 = unknown）时回退 `memory.view` → 同步 frb 要实例锁；
  worker 正持锁等 host reply → 主 isolate 与 worker 互等死锁。
- **触发**：宿主回调事件 memoryPtr=0 或指针失效。
- **修法**：memoryPtr 无效时直接回 abi 错误，禁止回退同步 view。

---

## P1 用户明显感知

### K-07 DNS 解析链无总超时（每个新域名首连必经）
- **位置**：`cdn_proxy.dart:756`（`InternetAddress.lookup` 无超时）、`:750-806`（系统→UDP→DoH→TLS 四段串行）。
- **机制**：系统解析可无限挂；之后 +1.2s +2.5s +7s，最坏 >10s。mpv 收到 200 前一直等。
  同源分片共享 `_resolving` 一起等。全在主 isolate（异步，不 ANR 但卡住该连接）。
- **修法**：lookup 与整链设总预算；系统/UDP/DoH 三源并行；失败写短负缓存。

### K-08 首页全量构建：N 源 × 12 卡同帧布局 + 整图解码测比例
- **位置**：`latest_sections.dart:28-37,107-113`、`bangumi_card.dart:85-97`、`cover_ratio.dart:38`。
- **机制**：首页 `ListView(children:)` 非懒；每源 `MasonryGridView(shrinkWrap:true)` 全部 layout；
  每卡 initState 用 `CachedNetworkImageProvider` 解整图测比例再 `setState`。
  装 4+ 源、首屏数据同时到达时，同帧布局数十张卡 + 数十次整图解码 → 掉帧/低端机 ANR。
- **备注**：这是本会话「按扩展分区」改动放大的；单源时无问题。
- **修法**：分区改 Sliver 懒加载；比例用小图采样或列表携带宽高。

### K-09 源主页触底翻页无闸 → 并发请求风暴
- **位置**：`source_page.dart:265-277`（`loadingMore = value.isLoading`）、
  `search_providers.dart:189-214`（`loadMore` 从不置 AsyncLoading）。
- **机制**：滚动通知每帧都满足条件 → `unawaited(loadMore())` 并发多次 `callLatest`，
  `_page` 也有竞态。快速甩到底部可稳定复现。
- **修法**：notifier 内加 `_loadingMore` 闸。

### K-10 插件安装/更新成功后仍在下载链内 await 清单刷新
- **位置**：`extensions_repo_page.dart:55-60`、`extensions_page.dart:111-126`、
  `plugin_updater.dart:74-99`。
- **机制**：`await pendingUpdates.refresh()` 里 `fetchManifest` 总预算 40s（下载另 60s）；
  期间 `_RepoCard._installing` / `PluginTile._updating` 一直转圈。安装已成功但按钮看起来卡死。
- **修法**：清单刷新异步化，不阻塞按钮复位。

### K-11 `pluginLatestProvider` 非 autoDispose 且 watch 整个 manager
- **位置**：`home_providers.dart:33-46`。
- **机制**：任意装/卸/改让所有源实例同时重算（N 路 15s 并发重拉）；卸载源的实例与缓存永不释放。
- **修法**：autoDispose + 只 watch 对应条目。

### K-12 宿主能力在主 isolate 上同步做重活
- **位置**：`.deps/.../capability/capabilities/xpath.dart:33-39`（`HtmlXPath…query` + jsonEncode）、
  `doc.dart:39-41`（整页 utf8.decode 由 `host.readStr` 同步读）、`host_runtime.dart:1155-1177`。
- **机制**：`_serveHostCall` 在当前 isolate 直接跑能力 invoke；解析期间 UI 不可响应，
  worker 停在 import 里等 reply。插件每次 latest/search 对数百 KB 页面做几十次 xpath → 成段卡顿。
- **修法**：xpath/doc 解析挪到 worker isolate（doc 已有 `doc_worker.dart` 隔离版本，可对齐）或 Rust 侧。

### K-13 `media_kit` 所有调用无超时、排队于同一把锁
- **位置**：`player_providers.dart:964/983/1661/1607`、`:239`（`onDispose(player.dispose)`）。
- **机制**：open/stop/seek 全无超时且排队同一静态 Lock；任一挂住时 dispose 永久排队。
- **修法**：所有 player 调用加超时，UI 侧超时即放弃。

### K-14 图片响应体无超时 → 占位永久
- **位置**：`io_file_service.dart:145-152`（正文交给 cache_manager，无读超时）。
- **机制**：超时只覆盖响应头（getUrl 20s / close 15s）；服务端发完头停发 body 时
  `decodeStream` 永不结束 → CachedNetworkImage future 永不 complete，占位永久。
- **修法**：给 body 流包总时限。

---

## P2 设计债

- **K-15** `_hostResults` 在 off-main 下 60s TTL 才清（`host_runtime.dart:1097`），期间
  「no host work」快速判定失效，卡死一律拖满 30s；64 条上限耗尽后 http 被拒。
  修：complete/原生投递后即移除。
- **K-16** 熔断打开后只能靠成功调用复位，而 `ensureCanCall` 调用前就抛 → 永不复位；
  更新时新实例继承旧 breaker（`lifecycle.dart:67-82`、`plugin_manager.dart:194-201`）。
  修：加半开/冷却；安装前移除旧 breaker。
- **K-17** `_refuel()` 在主 isolate 走同步 FFI（`host_runtime.dart:627-631`），与 F-02 同类；
  当前 PluginManager 未开 fuel，属潜伏项。
- **K-18** `plugin_updater` / `app_updater` 的 receiveTimeout 是分块间隔，涓流镜像可无限续命
  （`plugin_updater.dart:25-31`、`app_updater.dart:229`）。修：CancelToken + 总时限。
- **K-19** 主 isolate 同步文件活：`app_image_cache.dart:42`（逐文件 length 串行）、
  `download_manager.dart:774`（`deleteSync()` 删 GB 级视频、`models.dart:103` 大 JSON 主 isolate 解析）。
- **K-20** CdnProxy 首包 `moveNext` 与 `client.flush` 无超时（`cdn_proxy.dart:227,320`），
  半开连接逐条泄漏；`_measure` 的 `channel.timeout` 是事件间隔而非总时限（`:691`）。
- **K-21** 卡片 `context.push` 无节流，快速双击可压两个播放页/mpv 核心
  （`latest_sections.dart:133` 等 4 处）。
- **K-22** 收藏/历史 `ListView(children: [...])` 全量构建（`favorites_page.dart:108-169`）。
- **K-23** `logs_page` 每条日志 `version.value++`，日志页复制+过滤 1000 条（`app_logger.dart:133`）。

---

## 建议修复顺序

1. **K-01**（dispose 无在途保护）—— 与已修两条同源，触发场景是日常的「更新/删除插件」，
   失败后果是线程池耗尽的全域冻结。
2. **K-02**（截图无超时）—— seek 是高频手势，一条超时降级即可拆掉整条锁链。
3. **K-03 / K-04**（下载与探活无总超时）—— 半死 CDN 下的确定性卡死。
4. **K-05**（启动页兜底没覆盖设置读取）—— 唯一能把启动页永久钉死的路径。
5. **K-07**（DNS 链总预算）—— 每个新域名首连必经，最不可控的一段。
6. **K-08 / K-09**（首屏全量构建、翻页无闸）—— 用户可稳定复现的掉帧/请求风暴。

---

## 修复记录（2026-12-13，全部 20 条已落地）

应用侧 26 文件 + 新增 `lib/core/nav/push_guard.dart`；引擎侧 4 文件 + 1 新测试，
已同步到 `.deps`（无需重编原生库）。门禁：app 173 通过，引擎根 44 通过，
harness 168 通过 / 9 跳过。

| # | 修法要点 |
|---|---|
| K-01 | 引擎 `_pumpAsync` 每次 await 吃剩余预算 + `_disposed` 早退；应用侧 `PluginManager` 按实例在途计数，`installBytes`/`removePlugin`/`reload` 先 `_waitIdle` 再 dispose |
| K-02 | `screenshot` 1s 超时，失败降级不盖冻结帧并**继续 open** |
| K-03 | 分片正文 `body.stream.timeout(20s)`（块间空闲）+ 单段重试 2 次（退避 1s/2s）；`_activeCount` 归还路径仍唯一（finally） |
| K-04 | `_playlistAlive` 整段 6s 预算，`getUrl/close/drain` 各取剩余；超时 `close(force:true)` |
| K-05 | `AppSettings.load()` 3s、桌面 `windowManager.ensureInitialized()` 2s，超时用默认值继续 |
| K-06 | 引擎 `memoryPtr <= 0` 时不执行回调，直接回零结果；`readBytes` 在服务 worker 回调时禁止回退同步 `memory.view` |
| K-07 | DNS 系统/UDP/DoH 三源并行，总预算 6s，TLS 3s 分 8 路；空结果 30s 负缓存（最坏 12.7s → ≤6s） |
| K-08 | 首页改 `CustomScrollView` + 每源 `SliverMasonryGrid` 懒构建；比例采样改 `ResizeImage(width:64)`。20 源 ×12 卡首帧建卡 240 → 42 |
| K-09 | `SourceLatest._loadingMore` 在途闸，页码只在闸内提交 |
| K-10 | 安装成功后先乐观移除待更新项，再 `unawaited(refresh())`，按钮不再等清单 |
| K-11 | `pluginLatestProvider` 保留 `select` 单条目（无关插件变更 0 次重算）。**不用 `autoDispose`**：启动预取无监听者，取到即被释放、结果丢弃（实测 `[build, dispose, data]`） |
| K-12 | xpath 改 `registerPending + Isolate.run`（传字节、isolate 内 utf8 解码），形状不变 |
| K-13 | 统一 `_playerCall` 超时：open 15s，stop/pause/seek/setRate 5s；`dispose` 按上游 #1430 不动 |
| K-14 | 图片 body 流 20s 总截止（`_withDeadline`），onDone/onError/onCancel 只关闭一次 |
| K-15 | worker 发起的 host 结果 `postEventResponse` 成功后即移除；pump 死锁判定加 5s 宽限 |
| K-16 | 熔断加 `reset()` + 60s 冷却半开探测；`dispose` 前先 reset 再移除 |
| K-17 | 已评估不可达（未启用 fuel），仅加注释约束「启用 fuel 前须并入 Rust」 |
| K-18 | `plugin_updater` / `app_updater` 每源独立 `CancelToken` + 硬截止（清单 20s、wasm 30s、APK 3min） |
| K-19 | `deleteSync` → 异步；大 JSON（>64KB）`Isolate.run` 解码；缓存统计 32 并发 stat |
| K-20 | 首包 `moveNext`/`flush` 各 5s，`_measure` 5s 总时限；失败销毁 client，杜绝半开泄漏 |
| K-21 | `pushOnce` 按 location + 500ms 窗去重；一级 tab 仍 `context.go` |
| K-22 | 收藏/历史改 `ListView.builder` |
| K-23 | 日志改串行链 + 微任务批量 flush，生命周期切后台即 flush；会话内 1MB 上限；`version` 同轮只 +1 |

### 仍未处理（本次范围外，留档）

- `media_kit` 的 `player.dispose()` 仍无超时（上游 #1430 竞态窗口），热重启/退出时
  理论上仍可能占锁待上游修。
- `CdnProxy._upstreamToClient/_clientToUpstream` 转发隧道无空闲超时，半死上游可长期
  占用两端 socket。
- `_fetchPlaylistText` 各阶段各 4s、`_pick` 的 `_fastest` 各候选 0.7s，均无总预算。
- 日志批量 flush 在进程被 `kill -9`/ANR 强杀时仍可能丢同轮未落盘的少量条目
  （已用微任务窗口 + 生命周期 flush 三层缓解）。
