# 优化清单（2026-12-04 审查）

5 路并行只读审查的汇总结果：播放器核心、网络/插件链路、页面与交互、性能与架构、
未提交改动的回归审查。基线：`main` 提交 `918ccc4 / 10c830b / b43345d / 59964ad`
（含双全屏入口、material_ui 迁移、CDN/起播自动重试）。

优先级约定：**P0 = 发版前必修（回归或高影响）**，P1 = 高价值（中高影响、成本小~中），
P2 = 体验/质量（有空再做）。成本：小 / 中 / 大。

---

## P0 发版前必修

### OPT-01 go_router 不认识 material_ui 的 MaterialApp，全站路由转场静默消失

- **状态**：✅ 已完成：`MaterialGoRoute` 显式包 `MaterialPage`（`lib/core/nav/material_go_route.dart`，提交 `c5907d3`），不依赖 go_router 的 MaterialApp 探测。
- **证据**：go_router-17.0.0 的 `lib/src/pages/material.dart:12` 用
  `findAncestorWidgetOfExactType<MaterialApp>()` 判定，这里的 `MaterialApp` 来自
  `package:flutter/material.dart`；`lib/app.dart` 用的是 material_ui 的同名类（两个
  不同实现）。除 `/player`（`CustomTransitionPage`）外所有 `GoRoute(builder:)` 命中
  失败 → 走 WidgetsApp 分支 → `NoTransitionPage`，Hero 也退回线性 `RectTween`。
  静态检查与现有测试均不报。
- **影响**：整站页面进出/返回动画、Hero 弧线动画全部失效。
- **修法**：升级 `go_router ^18.1.5`（依赖 `material_ui ^1.0.0`；它要求
  sdk `^3.12.0`，需同步抬高本项目 `environment.sdk` 下限）。注意 17→18 的 API 变更，
  升级后跑全量测试 + 真机看转场。临时替代：给每条 GoRoute 显式
  `pageBuilder` 返回 material_ui 的 `MaterialPage`。
- **验证**：`GoRouter(debugLogDiagnostics: true)` 不再打印
  `Using WidgetsApp configuration`。

### OPT-02 错误页「换个源」在从未进过搜索 tab 时丢关键词

- **状态**：⏳ 未做：`SearchIntent` 常驻监听已加，但 `SearchPage.initState` 只 `addListener`，未在挂载时 `take()` 排空；`StatefulShellRoute` 分支默认不 preload，未进过搜索 tab 时通知仍会丢。
- **证据**：`lib/features/player/pages/player_page.dart:1246` `SearchIntent.request()`
  后立即 `context.go('/search')`；`SearchPage.initState`（`search_page.dart:36`）只
  `addListener`，`take()` 仅在收到通知时执行；`StatefulShellRoute` 分支默认不 preload，
  未挂载时通知直接丢失。
- **触发**：冷启动 → 详情 → 播放 → 错误 → 换个源（最常见路径，首次必现）。
- **修法**：`SearchPage.initState` 里 `addPostFrameCallback` 调一次
  `_applyExternalSearch()`（判 `mounted`），挂载即排空 pending。
- **测试**：新增「首次进入搜索 tab 后换源」用例。

### OPT-03 起播自动重试会在退页/手动暂停后把播放重新拉起来

- **状态**：✅ 已完成：`pauseOnExit` 置 `userPaused/_backgrounded` 并 pause；`_startExitWork` 取消 `_startupWatch`；看门狗回调判 `userPaused || _backgrounded` 直接返回（`player_providers.dart:640`）。
- **证据**：`player_providers.dart:849` 的 `_startupWatch` 不判 `_userPaused`、不判页面
  存活；`player_page.dart:164` 的 dispose 只 `pauseOnExit()`，而
  `pauseOnExit()`（`player_providers.dart:1176`）不取消 `_startupWatch`；
  `retryPlayback`（`:1121`）在 `_reopenAt` 后显式 `play()`。
- **影响**：退到首页 30s 后后台出声；用户暂停意图被覆盖。
- **修法**：`pauseOnExit()` 取消 `_startupWatch`（顺带 `_stallWatch`、`_cacheProbe`）；
  `_startupWatch` 回调开头判 `if (_userPaused) return;`。补「退页后 30s」测试。

### OPT-04 倍速与单例 Player 脱节

- **状态**：✅ 已完成：`_open` 后统一下发 `player.setRate(state.rate)`。
- **证据**：`PlayerViewState.rate` 默认 1.0（`player_providers.dart:83`），`load()` 重建
  状态（`:476`），`_open`/`_reopenAt` 从不下发 rate；唯一写入点是 `setRate`（`:1313`）。
  media_kit 的 `stop(open:true)` 保留 rate，mpv `speed` 不会自动复位。
- **影响**：设 2x 退出后再进任意视频，UI 显示 1.0x、实际 2x；长按倍速松手按
  `state.rate` 恢复，会把 2x 静默改回 1x。
- **修法**：`_open()` 在 `player.open` 后统一 `await player.setRate(state.rate)`。
  补「设速→退出→重进」回归测试。

### OPT-05 下载进度逐块重建整个应用根节点

- **状态**：⏳ 部分完成：`_throttledProgress` 已有 300ms 节流；`app.dart` 仍 `watch(downloadManagerProvider)` 且 `_patch` 每次 `version++`。
- **证据**：`lib/app.dart:33` 在 `HeHeApp.build` 里 `ref.watch(downloadManagerProvider)`；
  每个进度回调 `_patch` 换新列表并 `DownloadGateway.version.value++`
  （`download_manager.dart:108-144`，由 Dio `onReceiveProgress` 触发）。每次重建都会
  重新执行 `AppTheme.light()/dark()`（`app_theme.dart` 无缓存），带动 MaterialApp/
  Overlay/本地化子树。`_throttledProgress`（`:146-172`）在 `<300ms` 分支反而 `_patch`，
  节流名不副实，且 `_lastWrite` 是多任务共享的单一字段。
- **影响**：下载期间持续向 UI isolate 投放整棵根树构建，播放中下载尤其明显；
  DB 落盘反而被全局窗口拖慢。
- **修法**：删除 `app.dart:33`（`main.dart` 已显式实例化，Provider 非 autoDispose）；
  UI 进度按 id 做 200~500ms 节流、持久化每任务独立 300ms；`version` 只在状态变化
  （queued/downloading/paused/done/failed）时 +1，字节进度不触发。顺带把
  `buildAppRouter()` 移出 build 做缓存。

### OPT-06 插件启动装载两次且旧实例泄漏

- **状态**：✅ 已完成：`PluginManager.load()` 单飞（`_loading ??=`），启动重复装载已去重。
- **证据**：`plugin_manager.dart:37-44` `build()` 里 microtask `load()`；`main.dart:86-94`
  又显式 `load()`；`load()` 无单飞，`_sync()`（`:48-53`）直接覆盖状态、不 dispose 被替换的
  实例。
- **影响**：启动 WASM 编译/实例化翻倍；被覆盖实例泄漏到进程结束；首页各源 `callLatest`
  被失效两次、拉两轮。
- **修法**：去掉其一的自动 load，或加 `Future<void>? _loading` 单飞；`_sync` 按 package
  差集 `dispose()`。改后跑 `plugin_manager_test.dart` / `extensions_page_test.dart`。

### OPT-07 CDN 探针每次起播重跑 + 失败时用 master 清单测速并钉死坏节点

- **状态**：⏳ 部分完成：`prefer` 已有缓存选路与失败不钉死；未命中缓存时仍会重测。
- **证据**：`cdn_proxy.dart:231` 的 `prefer()` 全程不读 `_cache`，只在探测后写缓存；
  `player_providers.dart:797/828` 每次 `_open` 无条件 await（≤3s）；`:241-249` 清单拉取
  失败时仍用原始 master URL 测吞吐（注释自认该样本无效）；`:255-259` 只要有速度就钉
  10 分钟；`_measure`（`:331`）不校验 content-type，错误页 HTML 也算样本。
- **影响**：每集切换白等 ≤3s 且重复耗探测流量；DNS 不稳的源（ppqrrs）反而被钉到慢节点
  10 分钟，播放中途周期性欠载。
- **修法**（两条必须一起做）：`prefer()` 开头读 `_cache` 命中即返回；用户自配代理时
  跳过；`text == null` 直接放弃本轮探测；`_measure` 校验 `Content-Type` 或首字节
  `#EXTM3U`，失败记 warning。

### OPT-08 下载零重试

- **状态**：✅ 已完成：分段/直链下载接入重试（`DownloadFetcher._fetchSegmentWithRetry`，2 次重试），仅超时/连接类可重试。
- **证据**：`download_manager.dart:508-514` 分段循环直接 await，无 attempt/backoff；
  直链 `:367-392` 的两轮循环只用于 Range 回退，不覆盖网络异常。
- **影响**：已下几百 MB 的任务遇一次 CDN 抖动即整体失败，弱网失败率放大。
- **修法**：分段与直链各 2~3 次指数退避（0.5/1/2s），每次前检查 `CancelToken`；
  仅对超时/连接类 `DioException` 重试，4xx 不重试。

---

## P1 高价值

| ID | 问题 | 证据 | 修法 | 状态 |
| --- | --- | --- | --- | --- |
| OPT-09 | 播完拖进度/跳段不清 `ended`：结束面板常驻、5s 落库永久跳过 | `player_providers.dart:1225/1251` 未清；`saveProgress` `:1347` 直接 return | `seekTo`/`_reopenAt` 清 `_ended`/`state.ended` 并按目标续播 | ✅ 已完成：`seekTo` 判 `wasEnded` 清 `_session.ended`/`userPaused`/`state.ended`，过滤列表走 `_reopenAt(forcePlay:true)`，否则 seek 后 `play()`；回归测试 `test/features/player/player_controller_state_test.dart`「saveProgress 门控与播完后 seek 清 ended」 |
| OPT-10 | 桌面/大屏横屏窗口被强制套全屏壳（分支缺 `_immersive`），正文不可达、返回空转 | `player_page.dart` `_buildShell` 横屏窗口分支；`onBack` 原先写死 `_exitImmersive` | 横屏窗口保留全屏播放壳，`onBack`/`onFullscreen` 按 `_immersive` 区分：非沉浸 `maybePop`、退出全屏按钮传 null | ✅ 已完成：`onBack: _immersive ? _exitImmersive : maybePop`、`onFullscreen` 非沉浸传 null（平板横屏不再被 portraitUp 锁住退出，见 `_lockPortrait`；平板横屏非沉浸与全屏共用常驻 `TabletSplitBody`（视频子树单实例不重建、右侧正文 Offstage 保活），点全屏切换沉浸态，退出回分栏页且保留选集状态） |
| OPT-11 | 全屏没有播放/暂停按钮（竖屏暂停键全屏不渲染，注释前提不成立） | `player_immersive_controls.dart:63-124` 无暂停项；`player_video_area.dart:276` 中央键只在 `!playing` 显示 | 需按设计稿（帧 21:21）确认：ImmersiveControls 加播放/暂停项 | ⏳ 部分完成：`0c0b1e6` 全屏双击统一暂停/播放；`ImmersiveControls` 仍无播放/暂停项（仅选集/倍速/比例/锁屏/退出），中央播放键只在暂停时显示、`PlayerCtrlRow` 的播放/暂停键只在竖屏 |
| OPT-12 | seek 重开前 `screenshot()` 无超时：原生卡住永远转圈无出口 | `player_providers.dart:1273` 直接 await，仅 catch | `.timeout(300ms, onTimeout: ()=>null)`；可顺带给 open 包超时入可重试错误态 | ✅ 已完成 |
| OPT-13 | 写库后首页/我的列表不失效：返回首页进度依旧、收藏/追番计数不更新 | 列表 provider 均普通 `FutureProvider`（`home_providers.dart:15`、`me_providers.dart:15`）；`saveProgress`、`toggleFavorite/Follow` 只 invalidate 单条 | 加 data 层 `dbRevisionProvider` 由写操作 bump，列表 `ref.watch` 它；或显式 invalidate | ✅ 已完成：`FollowsRepository.watchUpdates()` + `refreshOnTableUpdates` 接入 `followsProvider`（历史/收藏/缓存大小此前已接；`followsListProvider` 已随追番列表页删除）；回归测试 `test/data/provider_freshness_test.dart` |
| OPT-14 | 预载直链无时间戳/无失效回退：30 分钟后换集吃过期直链 | `player_providers.dart:193-211` 只存 `StreamInfo`；`:720` 命中即用 | 条目加时间（10min TTL）；打开失败且来源是预载缓存时清掉重解析一次 | ⏳ 未做 |
| OPT-15 | 下载完全绕过 CDN 优选/DNS 兜底：同类源「能播不能下」 | `download_manager.dart:36` 裸 Dio，全文无 `CdnProxy` | Dio 加 findProxy（https 走本地代理，失败回退直连）；下载前 `prefer` 一次 | ⏳ 未做 |
| OPT-16 | HLS 判定只认 `.m3u8`，下载侧 HEAD 不带鉴权头 | `player_providers.dart:257`；`download_manager.dart:335-353` HEAD 无 headers | 抽共享 `looksLikeHls(url, headers)`：HEAD 带头、非 2xx 回退 GET 前 1KB 看 `#EXTM3U` | ⏳ 部分完成：`DownloadFetcher.looksLikeHls(url, token)` 已带 CancelToken、按 content-type/重定向识别；HEAD 不带 headers、未回退 GET 前 1KB 看 `#EXTM3U`；播放侧未共用 |
| OPT-17 | 播放器退出后仍占 ~100MB 解码缓冲 | `player_providers.dart:224-239` 96MB 内存缓存；退出只 `pause()` 不 unload | dispose 后 `player.stop()` 释放（不 dispose Player），真机回归首帧/续播 | ✅ 已完成 |
| OPT-18 | 外观行永远显示「亮色 ·」 | `me_page.dart:256` 只用 `palette.name`；`me.appearanceValue` 写死「亮色」 | 按 `themeModeProvider` 取 `me.modeLight/Dark/System`；色板名进 l10n | ⏳ 部分完成 |
| OPT-19 | 底部导航/启动页/源主页硬编码中文 | `app_bottom_nav.dart:25` 字面量；`splash_page.dart` 未挂 i18n；`source_page.dart:65` | 接已有 `nav.*`/新增 key；启动页补 delegate；清理 30 个闲置 key | ✅ 已完成：启动页挂 `FlutterI18nDelegate` + 支持 zh/en，文案迁 `appTitle`/`splash.*`；源主页提示/搜索/空态走 `search.sourceHint`/`search.search`/`search.noResult`；测试 `test/core/splash_page_test.dart`、`test/features/search/source_page_test.dart` |
| OPT-20 | 下载 `doneSegments` 先于 `flush` 落库，杀进程可拼坏片 | `download_manager.dart:531-544` 先记段再 flush；恢复按 `doneSegments` 跳过 | flush 之后再持久化段号，或每段写完显式 flush | ⏳ 部分完成：finally 中 `_persist(doneSegments)` 在 `sink.flush()` 之后；但循环内每段 `_throttled(doneSegments)` 仍在 `sink.flush()` 之前（download_fetcher.dart:363 vs 370） |


---

## P2 体验/质量

- **OPT-21** 收藏/历史直接展示插件包名（`watch_history_page.dart:245`、
  `favorites_page.dart:291`）→ 建 `package → 站点名` 映射，缺失回退 host。
- **OPT-22** 搜索结果「按相关度 ▾」是无响应的假按钮（`search_page.dart:505`）→ 接
  PopupMenu 纯前端排序，或去掉箭头与主色。
- **OPT-23** 首页「最近更新」全空时整块消失无空态（`merged_latest_section.dart:28`）→
  加空态 + 刷新入口。
- **OPT-24** 封面比例失配时按原图解码两份并逐行模糊（`adaptive_cover.dart:84-94` 未传
  尺寸）→ 传 cacheWidth/Height、小卡跳过模糊。
- **OPT-25** 33 处次级文字 `onSurface` 45%、11~13px，对比度约 2.7:1（WCAG AA 需 4.5:1）
  → 统一提到 0.65 或新 tertiary token。
- **OPT-26** 多处点击区 <48dp（管理/清空/完成/清除/更多）、底导无 `Semantics(selected)`
  → 扩大命中区 + 补语义。
- **OPT-27** 日志运行期无上限、`_persist` 无写队列、启动全量回读、日志页强拉到底
  （`app_logger.dart:44/130`、`logs_page.dart:59-80`）→ 单链写队列 + 字节计数轮转 +
  仅贴底时自动滚动。
- **OPT-28** 启动网络扇出无并发上限：全插件并发 `callLatest`、首帧后串行追番
  `callDetail`、更新检查抢首屏（`home_providers.dart:29-114`、`app_shell.dart:43`）
  → 并发池 3~4 + TTL + 失败可重试。
- **OPT-29** 暂停挂页仍每 5s 双表 delete+insert 落库（`player_page.dart:250-259` 条件
  只有 `started`）→ 加 `playing` 条件或位置未变跳过。
- **OPT-30** `_pick` 无单飞：并发 CONNECT 放大 DNS/探测（`cdn_proxy.dart:362`）→
  in-flight Future 共享 + 失败短 TTL。
- **OPT-31** `retrying` 换集漏清 + 重试预算成功不复位（`player_providers.dart:704/969`）
  → 初始状态统一 `retrying:false`；首个 tick 重置 `_startupRetries`。
- **OPT-32** 全屏 fill 分支直接子节点 `Listener` vs `Transform`，全屏往返重建 Video
  子树（`player_page.dart:644-658`）→ fill 分支也套 `Transform.rotate(angle:0)`，待真机
  逐帧验证黑闪。
- **OPT-33** 横屏进度条复用 PlayerSeekBar 后，拖动时左右数字不跟手、触控带 32→20
  → PlayerSeekBar 暴露预览回调；横屏容器补最小高度。
- **OPT-34** `_fs` 已成死代码（只被赋 0/1）→ 兜底恢复 forward/reverse，或改 bool 并
  删除 controller。
- **OPT-35** 反馈提交失败静默（`feedback_page.dart:143`）、Toast 与 SnackBar 混用、
  非首页 tab 返回键行为待验证、源主页缺「插件已卸载」空态。


### P2 逐项状态（2026-12-23 核对）
- **OPT-21** ⏳ 未做：仍展示包名。
- **OPT-22** ⏳ 未做：排序按钮无响应。
- **OPT-23** ⏳ 未做：无显式空态。
- **OPT-24** ⏳ 部分完成：`decodeWidth` 已加，AdaptiveCover 未用。
- **OPT-25** ⏳ 未做：对比度未统一。
- **OPT-26** ⏳ 未做：命中区/语义未补。
- **OPT-27** ✅ 已完成：有上限与批写队列。
- **OPT-28** ⏳ 部分完成：未设全插件并发池。
- **OPT-29** ✅ 已完成：`saveProgress({onlyWhilePlaying})` 在页面 5s 周期落库时读 `player.state.playing` 跳过暂停挂页（暂停/退出/切后台/换集仍显式落库）；`_syncProgressTimer` 简化为 `saveProgress(onlyWhilePlaying: true)`；回归测试 `test/features/player/player_controller_state_test.dart`「saveProgress 门控」。
- **OPT-30** ⏳ 未做：`_pick` 无单飞。
- **OPT-31** ✅ 已完成：换集复位 retrying。
- **OPT-32** ✅ 已完成：fill 分支统一 Transform。
- **OPT-33** ✅ 已完成：预览回调已接入。
- **OPT-34** ✅ 已完成：`_fs` 为展开动画控制器。
- **OPT-35** ✅ 已完成：Toast 统一、反馈失败有提示。

---

## 已核验非问题（无需二次排查）

- 全屏 fill 分支不会布局两次正文（两条分支 Stack index 0 结构可复用 element）。
- 手机竖屏全屏不会被系统自动旋转：手机（`Breakpoints.isHandset`）进播放页有 `portraitUp` 锁；平板不锁方向，交还系统自由旋转。
- 横屏窗口 clamp 修复正确（`math.min/max` 保证上下限有序）。
- `package:flutter/material.dart` 已零残留；`material_ui`/`cupertino_ui` 已进
  pubspec 与 lock；本地化 delegate 来源一致。
- 进度条测试已改为像素语义并含最小宽度用例。

## 测试缺口（建议补）

1. **PlayerController 运行时状态机**：起播 30s 看门狗/自动重试、停滞 12s/30s 升级、
   `_requestEpoch` 防串台、`saveProgress` 门控、「退页后 30s 重试」。
   → ✅ 已补：`test/features/player/player_controller_state_test.dart`（起播重试/预算用尽、
   停滞升级、换集代际、saveProgress 门控与播完 seek、退页/切后台后不重试、在途 load 作废）。
2. **DownloadManager 运行时**：并发闸、同任务双 resume、pause/resume 竞态、进度节流
   语义、`doneSegments` 与落盘顺序。
   → ✅ 已补：`test/features/downloads/download_manager_runtime_test.dart`（loopback HTTP
   实测并发闸 ≤2、双 resume 单循环、软/硬暂停断点续传与 doneSegments 落盘、失败落态、进度节流）。
3. **跨页数据新鲜度**：写历史/收藏/追番后首页与我的 provider 更新；`pluginLatest`
   各源独立加载、单源失败隔离与下拉刷新分支。
   → ✅ 已补：`test/data/provider_freshness_test.dart`（历史/收藏/追番写后各 provider 自动刷新；
   `pluginLatest` 各源独立/失败隔离/未装源空表）。

## 建议批次

1. **批次 A（发版前）**：OPT-01、02、03（回归）→ OPT-04~08（高影响低成本）。
2. **批次 B**：OPT-09~20 按页面/模块分批（播放器 → 下载 → 首页/我的）。
3. **批次 C**：P2 清单随版本迭代顺手做；33/34 与全屏改动合并处理。
