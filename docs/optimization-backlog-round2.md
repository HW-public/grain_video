# 设计缺陷与遗留问题（第二轮审查，2026-12-05）

5 路并行只读审查：播放器状态机、数据一致性与并发、插件引擎边界、导航路由与深链、
最新改动回归。基线含 `918ccc4 / 10c830b / b43345d / 59964ad / 620adde` 与当前未提交改动
（轮播卡玻璃改版、`detachPage()` 退页释放）。

**与第一轮 `docs/optimization-backlog.md`（OPT-01~35）互为补充，不重复。** 本轮的判别标准：
找**结构性/架构性缺陷**（同一类 bug 会反复长出来的地方），而不是逐个打补丁。

优先级：P0 = 会静默损坏数据或让用户明显感知（后台出声、坏文件、跨会话错误页）；
P1 = 明确的用户可见问题；P2 = 设计债，排期处理。

---

## P0 必修

### R2-01 退页/切后台不作废 in-flight `load()` → 后台出声（两个代理独立复现）

- **状态**：✅ 已完成：`_startExitWork()` 递增 `_requestEpoch` 并置 `_attached=false`；`open` 显式 `play: _attached && !_backgrounded`；退页后 in-flight 结果按 epoch 丢弃。
- **证据**：`_requestEpoch` 只在 `load()`（`player_providers.dart:467`）里递增；
  `pauseOnExit():1176` / `detachPage():1197` / `_startExitWork():1208` 都不碰它。
  `_open:836` 用 `player.open(Media(...))` 默认 `play: true`；`_open:779` 会**重建**
  被 `detachPage` 清空的订阅，`:843` 重新武装看门狗。
- **触发**：慢源（`callWatch`/HLS `prepare` 最长 6s）解析中按返回或 Home →
  dispose 全部执行完、await 恢复 → 照常 `open(play:true)` → **首页/后台开始出声**，
  日志订阅与看门狗也一起复活（即 `detachPage` 想根治的问题从另一条路径复现）。
- **修法**：`_startExitWork()` 开头 `_requestEpoch++`；所有 `_open`/`_preloadNext`/状态写入
  校验 `epoch == _requestEpoch && attached`；`open` 显式传 `play: attached`。
- **影响**：高（最易被投诉）｜**成本**：小

### R2-02 流回调无代际校验 → 旧集 EOF 污染新集，且永久跳过本集落库

- **状态**：✅ 已完成：流监听绑定 `openId`（`_listenerEpoch`/`_requestEpoch`），全部回调先校验代际，旧集 EOF 不再污染新集。
- **证据**：代际只用于 open 路径与起播看门狗；`_completedSub:988-1001`、position 回调
  `:924-977`、`buffering:979-985`、`width/height:1022-1031` **全无** epoch/session 判断。
- **触发**：切集时旧文件的 end-file 事件由 mpv 异步投递，可能在新集 `_mediaReady=true`
  之后到达 → 对新集写 `ended=true`、`_ended=true`、`_userPaused=true`。
- **后果**：新集刚起播就弹结束面板；`_ended=true` 让 `saveProgress`（`:1404`）**永久跳过
  本集所有进度落库**，直到下一次 `_open`。静默丢进度，极难复现。
- **修法**：监听建立时捕获 `openId`（epoch+session 组合），回调内不匹配即丢弃；
  `_ended` 由状态机在 `completed(openId==current)` 时进入。
- **影响**：高｜**成本**：小

### R2-03 下载软暂停收尾窗口内点「继续」→ 半截 HLS 文件被标成 done

- **状态**：✅ 已完成：`_desired`/`_epoch` 期望态代际守卫；`markDone` 前硬校验分段完整；提交 `fa7394c`。
- **证据**：`download_manager.dart:540` 分段循环遇软暂停 `break`；`:290` 用
  `final softPaused = _softPause.remove(row.id)` 判定；`:297-299` `!softPaused &&
  !token.isCancelled` → `markDone`。而 `resume:639-645` 只要 `_tokens.containsKey(id)`
  就 `_softPause.remove(id)` 并 return。软暂停 break 与 `markDone` 之间隔着
  flush/close/updateProgress 三个 await（`:543-565`）。
- **触发**：HLS 任务分段过半点暂停 → 收尾 await 窗口内点「继续」→ 旧循环读到
  `softPaused=false` → **markDone + 完成通知**，但 `doneSegments < totalSegments`。
- **后果**：DB/UI 都显示已完成，离线播放到中途戛然而止，无任何日志异常。
  反向序列（立即取消后点继续）则是用户意图被吞、最终仍 paused。
- **修法**：每任务引入期望态 `_desired[id] ∈ {run, stop}` + 代际 `_epoch[id]`，
  终态写入前校验代际；`markDone` 前硬校验 `done == segments.length`，否则降级 paused。
- **影响**：高（静默损坏离线文件）｜**成本**：小（约 40 行，不动表结构）

### R2-04 无「会话对象」：`load()` 只重置一半状态，首帧建立在上一会话上

- **状态**：✅ 已完成：引入 `PlayerSession`（`load()` 统一 `reset()`/`beginOpen()`），会话状态整体复位。
- **证据**：`load()`（`player_providers.dart:464-487`）只重置 `state`、`_activeStream`、
  `_activeMediaUrl`、`_activeLocalPlaylist`、`seekFrame`；**不重置** `_position`、
  `_duration`、`_durationHint`、`_seekVisual`、`_resumePosition`、`_mediaReady`、
  `_userPaused`、`_ended`。而页面在 `addPostFrameCallback` 里才调 `load()`
  （`player_page.dart:118-135`），`build()`（`:468`）先读 provider。
- **触发**：上一会话停在错误页 → 返回 → 打开另一个视频 → 第一帧读到旧 state
  （`hasError=true`）→ 直接显示**上一个源的错误页与「换个源」标题**；播完退出时
  `ended/locked/fit/rate` 同样沿用。
- **修法**：引入显式 `PlayerSession`（args/epoch/media/timings/flags），`attach(args)`
  整体替换；页面 `initState` 同步 attach，不依赖 post-frame。
- **影响**：高（跨会话错误页）｜**成本**：中

### R2-05 schema 演进无守卫：改了表定义忘升版本，CI 全绿、老用户升级即崩

- **状态**：✅ 已完成：`test/data/schema_guard_test.dart` 守卫表结构/版本，`migration_test.dart` 覆盖历史迁移。
- **证据**：`database.dart:132-164` `schemaVersion => 4`，约定只写在注释；
  `test/data/migration_test.dart:15-29` 的期望 DDL 是硬编码 v1~v3 历史快照，
  **从不与当前表定义比对**；仓库无 `drift_schemas/`、无 `SchemaVerifier`；
  `onCreate` 走 `m.createAll()`（当前定义）。
- **触发**：给表加列但忘记升版本 → 新装正常；老用户升级 `onUpgrade` 不触发 →
  任意 select 抛 `no such column` → 整页错误态且无法自愈。测试仍全绿。
- **修法**：接 `drift_dev schema dump` + `schema generate` + `SchemaVerifier.migrateAndValidate`；
  补一条「当前 `createAll()` 与最新快照一致」的测试；迁移用 `switch (from)` + `default: throw`。
- **影响**：高（升级即崩）｜**成本**：中（一次性接入）

---

## P1 明确的用户可见问题

### R2-06 `push('/search')` 把分支页压进当前分支：底导错位、双实例、不自动聚焦

- **状态**：✅ 已完成：空态卡改用 `context.go(AppRoutes.search)`，一级 tab 统一 `go`。
- **证据**：`continue_watching_section.dart:416` 空态卡用 `context.push('/search')`；
  `/search` 是 `StatefulShellRoute` 的**分支路径**。go_router 17 的
  `_createNewMatchUntilIncompatible`（`match.dart:633-660`）+ `copyWith` 保留
  `navigatorKey`（`:426-433`）→ 目标页作为 `ImperativeRouteMatch` 塞进当前分支，
  `currentIndex` 仍为 0（`route.dart:1243/1348-1356`）。
- **后果**：底导高亮「首页」；`AppTabScope` 下发 `0` 使 `search_page.dart:64` 的焦点闸
  不满足 → **不自动聚焦**；再点底导「搜索」得到**第二个 SearchPage**；点「首页」
  却回到那个被 push 的搜索页。对照：「换个源」用的 `context.go('/search')` 是正确的。
- **修法**：空态卡改 `context.go`；全仓统一「进一级 tab 用 `go`/`goBranch`，只有二级页用 `push`」。
- **影响**：中高｜**成本**：小（1 行）

### R2-07 二次 `push('/player')` 共用单例 controller：新页覆盖旧页，返回不自愈

- **状态**：⏳ 未做：通知仍 `push(location)`，二次进入播放页共用 controller。
- **证据**：通知处理 `app_shell.dart:41-47` 无条件 `push(location)`；`playerControllerProvider`
  非 autoDispose（`player_providers.dart:364`）；卡片 tap 无防抖（`bangumi_card.dart:109`）。
- **触发**：在播放页 A 时点下载完成通知 / 快速双击卡片 → 栈上出现 B → B 的 `load()`
  覆盖 provider → 返回 A 显示 **B 的视频**；A、B 两页 5s 落库定时器同时打同一 controller。
- **修法**：入口「已在 `/player` 则 `replace`」或 300ms tap 去重；长期可考虑按 args family。
- **影响**：中高｜**成本**：中

### R2-08 暂停态 seek 伪造 `started=true` → 黑屏、无加载环、无错误、无重试

- **状态**：✅ 已完成：暂停态 seek 不再伪造 `started=true`，补 `_pausedFrameWatch` 首帧看门狗。
- **证据**：`_reopenAt:1341-1347` 在 `!wasPlaying` 分支直接
  `state = state.copyWith(started: true)`，无任何首帧/position 证据。而 `started` 的
  正常翻转（`:954-975`）是全文件**唯一**同时做四件事的地方：清 `_startupWatch`、
  `_startStallWatch()`（唯一调用点）、撤冻结帧、补做延后 seek。
  之后 `_startStartupWatch:853` 因 `started==true` 静默返回；`_startStallWatch:1105`
  因 `!playing && _userPaused` 静默返回。
- **触发**：播放 → 暂停 → 拖动进度条（本地过滤播放列表走 `_reopenAt`）→ 媒体未解出首帧
  但 UI 已认作已起播 → 3s 后冻结帧被清 → **黑屏无出口**，只能再点播放碰运气。
- **修法**：`started` 只由真实媒体证据置真；暂停态 seek 后保持「已暂停但未就绪」并
  武装独立的「暂停态首帧超时」看门狗。
- **影响**：中高｜**成本**：小

### R2-09 三个退出 API 语义重叠，看门狗被取消后无重启路径

- **状态**：✅ 已完成：退出路径收敛（`_startExitWork`/`detachPage`/`rearmStartupWatch`），看门狗有重建路径。
- **证据**：`pauseOnExit`（设 `_userPaused` + 取消 `_startupWatch`）、`detachPage`
  （`_startExitWork` + `stop()`）、`_startExitWork`（再设一次 `_userPaused` + 取消
  7 个订阅 + 3 个定时器并置 null）。`dispose`（`player_page.dart:165-167`）依次调用
  `pauseOnExit → saveProgress → detachPage`，前者完全是后者子集。`_startStartupWatch`
  的唯一重建点只有 `_open:843` 与 `_reopenAt:1351`。
- **触发**：慢源 30s 看门狗窗口内切后台（`inactive` 也会进来）→ 看门狗被取消 → 回前台。
  媒体还在、`started=false`，看门狗不重建 → **永久转圈、无错误、无重试入口**。
- **修法**：收敛为单一 `onDetached({bool releasingMedia})`；看门狗的取消/重建跟「阶段」
  绑定（回前台且 `!started` 时重建），而不是跟「哪个方法被调用」绑定。
- **影响**：中高｜**成本**：小

### R2-10 插件调用无超时预算，且 WASM 泵跑在 UI isolate

- **状态**：✅ 已完成：插件调用接入 `defaultTimeout`/`backgroundTimeout` 分层预算（泵移出 UI isolate 属引擎上游）。
- **证据**：`plugin_manager.dart:200-231` 四个 call 方法签名无 `timeout`，直接调引擎
  （引擎方法都接受 `timeout`，默认 30s）；全仓**没有一个调用点**传 timeout。
  引擎 `pump` 在 UI isolate 上执行 guest 字节码，只在 `Future.delayed(1ms)` 处让出。
- **触发**：首页对全部插件并发 `callLatest`，用户搜索又并发 `callSearch`，播放预载再
  `callWatch`。单个病态插件可让 UI 卡 7s（燃料上限），最坏叠到 30s。
- **修法**：四个方法加 `timeout` 并按语义分层（用户点击 30s、后台 8~10s）；
  泵移出 UI isolate **需回引擎上游修**。
- **影响**：高｜**成本**：小（应用侧）

### R2-11 插件生命周期与在途调用脱钩：装载/升级 dispose 正在服务的实例

- **状态**：✅ 已完成：`PluginManager` 按实例引用计数 `_inflight`/`_waitIdle`，`load()` 单飞后再替换。
- **证据**：`load():73` 开头即 `disposeAll()` 再 await 装载；`installBytes:166`、
  `removePlugin:179` 直接 dispose。引擎 `dispose()` 后旧 `pump` 仍在轮询 `take_result`。
  首页并发 `callLatest` + 扩展页刷新即可命中 → 该源在首页静默缺席。
- **与 OPT-06 的区别**：OPT-06 是双装载与覆盖泄漏，这里是 **dispose 与 in-flight 之间
  没有引用计数**，只装载一次也会中招。
- **修法**：per-entry in-flight 计数，归零才 dispose；`load()` 单飞；
  「新实例全部装载成功 → 原子替换 → 释放旧实例」。`dispose` 期间的泵保护**需回引擎上游**。
- **影响**：中｜**成本**：中

### R2-12 插件装载失败对用户完全不可见

- **状态**：✅ 已完成：扩展页空态区分 `loadFailureCount`，展示「装载失败 + 查看日志/重试」；更新检查失败有 toast。
- **证据**：`extensions_page.dart:71-75` 只看 `entries.isEmpty` 就渲染「暂无扩展」；
  `lastLoadFailures` 仅在手动刷新后的 toast 读一次；`plugin_manager.dart:40-43/85-91`
  的 catch 只记日志。Android 上 `instantiate` 抛 `UnsupportedError` 时尤其明显：
  「有 .wasm 但全部没装上」与「一个都没装」UI 完全一样。`pendingUpdatesProvider.refresh()`
  也 `catch (_) {}`，离线时点「检查更新」零反馈。
- **修法**：空态判 `lastLoadFailures > 0` 给「装载失败 + 查日志/重试」入口；刷新失败给非阻断提示。
- **影响**：中｜**成本**：小

### R2-13 异常边界不闭合：非 `GrainException` 逃出 `_guard`，错误文案给用户看技术原文

- **状态**：✅ 已完成：`_guard` 补 `on Object` → `PluginRuntimeException`；扩展页错误文案统一 `friendlyError`。
- **证据**：`plugin_manager.dart:234-252` 的 `_guard` 只 catch 三类，
  **无裸 `on Object` 兜底**；引擎 trap 时 `rethrow` 原始对象 → 最终靠
  `AppException.wrap` 的消息特征归类，插件消息含 "timeout" 就被误判成
  `NetworkException` 而非 `PluginTimeoutException`。`extensions_page.dart:205-210`
  的 `_run` 用 `'$prefix: $e'`，更新/删除失败显示技术异常原文。
- **修法**：`_guard` 补 `on Object` → `PluginRuntimeException`；`_run` 改用 `friendlyError`。
- **影响**：中｜**成本**：小

### R2-14 数据层无变更传播机制：同一事实 4 份缓存，写后只清自己那份

- **状态**：⏳ 部分完成：`refreshOnTableUpdates` 已用于 `recentWatchProvider`、`favoritesListProvider`、`watchHistoryListProvider`、`historyCacheSizeProvider`；`followsProvider`（home_providers.dart:27）与 `followsListProvider`（me_providers.dart:65）未接（`FollowsRepository` 无 `watchUpdates()`）。
- **证据**：数据层全是一次性 `select().get()`，`grep ".watch()" lib` 零命中；
  `home_providers.dart:15/20`、`me_providers.dart:45/49`、`bangumi_providers.dart:35/44`
  三套独立缓存；`home_providers.dart:110` 只 invalidate `followsProvider`，
  **同一张表的 `followsListProvider`（我的侧）永远旧**。
- **后果**：播放 10 分钟退出回首页，继续观看仍是旧进度；播放页点收藏返回「我的」
  计数与列表不变；首页更新追番总集数后「我的-追番」仍是旧的。
- **修法**（二选一，一次做对）：列表改 drift `select().watch()` 驱动的 `StreamProvider`，
  写只落库不手工 invalidate；或统一的 `dbRevisionProvider` 由所有写操作 bump。
  两条路都要**删掉 home/me 两份同表缓存**。
- **影响**：高｜**成本**：中

### R2-15 `delete+insert` 冒充 upsert：主键每 5s 变一次

- **状态**：✅ 已完成：历史写入改 `insertOnConflictUpdate`（唯一键 upsert），id 稳定。
- **证据**：`repositories.dart:30-52`（历史）、`:219-239`（追番）在事务内先 delete 再
  insert（`autoIncrement` 新 id），而表上已有 `uniqueKeys`（`database.dart:26-28/61-64`），
  本可直接 upsert。
- **后果**：「我的-历史」→ 进播放页 → 5s 落库删旧插新、id 变化 → 返回列表仍是旧 id →
  左滑删除影响 0 行、UI 乐观移除 → 刷新又回来。`heroTag: 'hs:${item.id}'` 同样漂移。
- **修法**：`insertOnConflictUpdate`（或定向 UPDATE）保留稳定 id。
- **影响**：中｜**成本**：小

### R2-16 收藏 `toggle` 被当删除复用 + 读改写不在事务内

- **状态**：✅ 已完成：收藏新增显式 `removeFavorite`；`toggle` 事务内 `DoNothing` 处理冲突（按钮 busy 态未加）。
- **证据**：`repositories.dart:153-181` `isFavorite`（SELECT）在事务外，随后二选一
  delete/insert；没有 `remove` 方法。`favorites_page.dart:46-55` 批量删除调 `toggle`
  期望删除；`bangumi_info.dart:104-110` 收藏按钮无 in-flight 遮罩。
- **后果**：①列表未刷新时批量删除 → `toggle` 读到 false → **重新插入**，「删除」变「收藏」；
  ②连点两次 → 两次 insert → `UNIQUE` 冲突抛 `SqliteException`（全仓零处理），
  toast 报失败但实际已收藏，invalidate 在异常路径被跳过。
- **修法**：新增显式 `remove`；`toggle` 用事务 + `insertOnConflictUpdate`/`DoNothing`；
  按钮加 busy 态。
- **影响**：中｜**成本**：小

### R2-17 `setProgress` 无条件 delete+insert 会「复活」刚取消的追番

- **状态**：✅ 已完成：`FollowsRepository.setProgress` 改为 `UPDATE ... WHERE`，0 行即忽略。
- **证据**：`player_providers.dart:1425-1436` 先 `find() != null` 再 `setProgress`（delete+insert）；
  取消追番走 `repo.remove`；`repositories.dart:211-240` 无存在性 WHERE。
- **触发**：5s 落库的 find 与 setProgress 之间用户点了「取消追番」→ 条目带进度重新出现。
- **修法**：改为单条 `UPDATE ... WHERE source_package=? AND bangumi_url=?`，
  影响 0 行即「未追，不处理」。
- **影响**：中｜**成本**：小

---

## P2 设计债

### R2-18 六个布尔 + `error` 是手工维护的「和类型」

- **状态**：⏳ 未做：仍是若干布尔 + error 的手工组合，未引入 `PlayerPhase` 和类型。
- 各转换点清的标记子集都不同（`switchEpisode` 不清 ended/retrying；`_open` 不清
  error/started/buffering/stalled/retrying；`_reopenAt` 不清 error/ended/retrying；
  `replay` 不清 buffering/retrying）。已产生 `ended=true ∧ error≠null ∧ started=false`、
  `stalled` 跨集泄漏、`retrying ∧ ended` 等非法组合。
- **修法**：`enum PlayerPhase { resolving, opening, playing, paused, buffering, stalled,
  ended, failed }`（failed 携带 error）替代 6 个布尔，变更收敛到单一 `_transition(to)`；
  `copyWith` 只承载正交字段（rate/fit/locked/episodes/cover）。这是根治 OPT-09/31/…
  一类「漏清」的唯一办法。
- **影响**：高（结构性）｜**成本**：大

### R2-19 播放页入参 8 处手拼 query，无统一构造入口

- **状态**：✅ 已完成：`playerLocation()` 统一构造 query（`route_queries.dart`），各入口复用。
- 8 个跳转点各拼一份字段/顺序不同的 query（`continue_watching_section:195`、
  `merged_latest_section:84`、`favorites_page:191`、`follows_page:68`、`search_page:454`、
  `source_page:131`、`watch_history_page:185`、`downloads_page:343`），解析端逐字段
  `?? ''`；全仓未用 go_router 的 `extra`。
- **修法**：`PlayerArgs.toLocation()` 用 `Uri(queryParameters:)` 作为唯一入口；
  大字段可走 `extra`，query 只留 `src/bangumi/ep` 使其可分享/可恢复。
- **影响**：中｜**成本**：小

### R2-20 无 `stateRestoration`、无 App Links

- **状态**：⏳ 未做：未开 `stateRestoration` 与 App Links。
- `GoRouter` 未传 `restorationScopeId`（全仓零命中）；清单只有 `MAIN/LAUNCHER`，
  无 `VIEW` intent-filter。进程回收后回首页栈全丢；外部链接无法进入。
- **修法**：开 `restorationScopeId`，至少让 `/player` 可被冷启动还原；外部深链按需补清单。
- **影响**：中｜**成本**：中

### R2-21 `IndexedStack` 常驻三分支但无统一可见性信号

- **状态**：⏳ 未做：`AppTabScope` 仍只传 index，无统一可见性信号。
- 全仓 0 处 `RouteAware`；`AppTabScope` 唯一消费者是 SearchPage。离屏「我的」仍
  watch 列表 provider 并重建；从二级页返回一级页没有「回到可见」回调可挂刷新；
  被覆盖的分支页感知不到自己不可见（计时/动画不停）。
- 这是 R2-06 的「不聚焦」与 R2-14 的「返回不刷新」的共同底层原因。
- **修法**：`AppTabScope` 扩成 `visible`（区分 tab 可见 / route 在最顶），或注册
  `RouteObserver`；至少把 `scheduleFollowsRefresh` 从 `build` 移到可见性回调。
- **影响**：低中｜**成本**：中

### R2-22 同一插件实例的并发调用无串行化（引擎 `last_error` 是 guest 全局单值）

- **状态**：⏳ 未做：同一插件实例并发调用未串行化。
- `PluginManager` 无锁/无队列；首页合并、搜索、播放预载、下载入队会同时打同一实例。
  引擎 `last_error()` 无 handle 参数，A 的泵可能读到 B 刚写的错误并按 A 的 op 抛出；
  `_refuel()` 也被并发叠加。
- **修法**：`PluginManager` 按 entry 维护单飞队列；`last_error` 按 handle 返回**需回引擎上游**。
- **影响**：中｜**成本**：小（应用侧排队）

### R2-23 沙箱只开燃料，未开 SSRF 白名单；每实例 Dio 绕过应用代理

- **状态**：⏳ 部分完成（引擎侧）：引擎内置 `PermissionPolicy` 从 metadata `permissions` 构造，v1 插件由 `permissions.net` 自动接管 SSRF 收窄（`lib/extension/README.md:26`）；v0.2 插件需显式 `enforceMetadata`；`PluginUpdater` 仍每实例自建 Dio，未注入代理。
- `PluginEntry.load` 只传 `consumeFuel`，`allowedHosts` 全仓从未设置（引擎白名单分支
  永不生效，签名插件可请求任意主机含内网）；每 `GrainPlugin` 自建 Dio，
  `PluginUpdater` 每次也 new 一个，均不吃应用代理配置。README 写 `perFuel: 100000`
  而代码是 `100000000`（文档漂移）。
- **修法**：应用侧从 metadata 组装 `allowedHosts`；`PluginUpdater` 单例 + 注入代理
  （Dio 注入属上游）；顺手修 README。
- **影响**：中｜**成本**：小（应用侧）

### R2-24 「当前集」有三份副本，`retryLoadDetail` 制造分叉

- **状态**：⏳ 未做：当前集仍有多份副本（`args.ep` / `currentEpIndex`），无 `EpisodeCursor`。
- `retryLoadDetail:656-663` 只更新 episodes/currentEpIndex，不动 `args.ep`；
  `saveProgress` 用 `args.ep`，`_preloadNext`/`currentEpisodeTitle` 用 index。
- **触发**：ep 直入 + 详情首败 + 重试成功（插件每次解析 URL 会变）→ `indexWhere` 返回 -1 →
  `currentEpIndex` 保持 -1 → 标题恒空、`nextEpisode` 永远 no-op、落库空 `episodeTitle`，
  且 `args.ep` 与 index 指向不同集。
- **修法**：唯一 `EpisodeCursor { episodes, index }`，url 由 `episodes[index]` 派生；
  `args.ep` 降级为 `load()` 一次性入参。
- **影响**：中｜**成本**：中

### R2-25 轮播卡背景解码过量（本轮改动引入）

- **状态**：✅ 已完成：`CachedImage` 加 `decodeWidth`，轮播卡背景按卡宽/4 解码并降 sigma。
- 背景 `CachedImage(width: box.maxWidth, height: box.maxHeight)`，而 `CachedImage`
  只把 **width** 转 `memCacheWidth` → 358dp 卡在 DPR 3 下按 1074px 宽解码，2:3 竖版
  封面约 6.9MB，再放大 1.15 + sigma20 模糊塞进 358×168；前景 `AdaptiveCover` 用不同
  `memCacheWidth` → 同 URL 两份解码。`PageView` 未开 `allowImplicitScrolling`，
  所以不是 3 页同时模糊，风险集中在滑页帧。
- **修法**：给 `CachedImage` 加只作用于 `memCacheWidth` 的 `decodeWidth`，背景传
  「卡宽/4 × DPR」；每页加 `RepaintBoundary`；sigma 降到 12~16。
- **影响**：中｜**成本**：小

### R2-26 168 高卡右列文本无行数上限

- **状态**：✅ 已完成：继续观看卡文本限行/溢出处理（`maxLines` + ellipsis/缩放）。
- `_ContinueChip` 的 Text 无 `maxLines/overflow`；右列可用 144dp，常规字体约 103dp，
  但 `textScale ≥1.3` + chip 换行会溢出（`mainAxisAlignment.end` 时溢出发生在上方，
  标签被切）。
- **修法**：chip 加 `maxLines:1, overflow: ellipsis`；标题行数按剩余高度动态算，
  或整列 `FittedBox(fit: scaleDown)`。
- **影响**：中｜**成本**：小

### R2-27 播放页 Hero 落点已在 `620adde` 删除，封面飞入动画静默失效

- **状态**：⏳ 未做：播放页仍无 Hero 落点（`heroTag` 全链路透传但无接收组件）。
- `grep -rn "Hero(" lib/` 只剩 `hero_cover.dart` 定义处，播放页零落点；
  `player_page_test.dart:151-165` 仍断言 `heroTag` 透传（测试通过但不验证动画）。
  `htag` 全链路（7 个入口 + routes + PlayerArgs）成了纯负担。
- **修法**：在骨架屏/视频区恢复落点，或明确移除 `htag/heroTag` 并同步文档与测试。
- **影响**：中｜**成本**：小~中

### R2-28 其它（证据齐全，低成本）

- **状态**：⏳ 部分完成：`_looksLikeHls` 已挂 CancelToken；`pendingFromVersions` 缺版本不再判可更新；五表仍无索引；`resetProgress` 仍无调用方。
- 横版封面在 96×144 小槽里 contain 后主体仅约 54dp（像贴纸），且触发第三份原图解码。
- 空态卡是浅色主色渐变，与深色玻璃卡视觉语言不一致（注释却写「同一视觉语言」）。
- `pendingFromVersions` 在插件缺 version 时恒判「可更新」，药丸永不清除。
- `/downloads?enqueue=1&...` 无任何生产者，且 `replace` 吞掉返回目标 → 删除。
- 取消语义不完整：`_looksLikeHls` 的 HEAD 未挂 CancelToken，点暂停最多再等 10s。
- 五表零索引（`grep CREATE INDEX` 零命中），`forBangumi`/`recent`/`_byId` 全表扫。
- `repositories.dart:386` `resetProgress` 无调用方（死代码）。
- 下载入队是 check-then-insert，两个入口的 `_busy` 只防自身按钮，并发双击会重复
  `callWatch` 并撞唯一约束（全仓无 `SqliteException` 处理）。

---

## 交叉印证（两个代理独立得出同一结论，可信度高）
- R2-01：worker-1（状态机视角）与 worker-5（最新 diff 视角）**独立**指出「退页不作废
  epoch → 在途 open 晚于 stop → 后台出声」。
- R2-09：worker-1 与 worker-5 独立指出「`pauseOnExit` 取消看门狗后无重启路径」。

## 建议批次
1. **批次 A（发版前）**：R2-01 → R2-02 → R2-03 → R2-05 → R2-04。
   前四条都是「静默损坏 / 后台出声 / 升级即崩」，且成本小。
2. **批次 B**：R2-06（1 行） → R2-08 → R2-09 → R2-10 → R2-12 → R2-13 →
   R2-15/16/17（三个数据库小改，可一次做完）。
3. **批次 C**：R2-14（需设计决策：drift stream 还是 revision，一次做对）→ R2-07 →
   R2-11 → R2-18（状态机重构，大）→ R2-19~R2-27。
4. **本轮改动先修**：R2-25（背景解码）、R2-26（文本溢出）、R2-01（退页 epoch）。

## 测试缺口
- 「退页后 in-flight `load` 不应 `play`」与「`detachPage` 后订阅可重建且不重复」。
- 「起播中切后台 5s 再回前台，30s 后仍能报错/重试」。
- 「旧集 EOF 晚到不得污染新集」（可用假 Player 注入事件序列）。
- 「软暂停收尾窗口内点继续不得标 done」。
- 「改表定义不升版本 → 测试必红」（R2-05 的守卫测试）。
- 轮播卡：多页轮播、dots 数量、大字体无 overflow。
