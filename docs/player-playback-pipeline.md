# 播放网络与缓冲链路

> 本文描述播放器从“打开一集”到“拖动进度条”之间的完整链路：mpv 缓冲调优、
> CDN 节点优选、HLS 广告断点过滤、seek 交互与重开策略，以及排障日志。
> 对应代码：`lib/features/player/providers/player_providers.dart`、
> `lib/core/net/cdn_proxy.dart`、`lib/core/net/hls_playlist_server.dart`。

## 1. 背景

第三方片源（maccms 系）有三个真实问题，都会表现为“播放卡顿/跳回开头/进度条乱”：

1. player 侧：`media_kit` 默认网络参数偏保守（`network-timeout=5`、磁盘缓存、
   32MB demuxer 队列），弱网下周期性欠载；
2. 源站侧：同一个域名在不同 DNS 下会解析到**快慢相差 20 倍**的不同 CDN
   节点（实测 7~9MB/s vs 0.35MB/s），mpv 每个分片都重新解析 DNS；
3. 片源侧：m3u8 里周期性插入广告段（`#EXT-X-DISCONTINUITY` + 时间戳归零），
   而 FFmpeg 的 HLS demuxer 不实现该标签，mpv 会把时间轴重置、跳回开头。

### 1.1 media_kit 属性下发（易错点）

公开的 `Player` 类**没有** `setProperty`。所有 mpv 属性必须打到
`player.platform`（NativePlayer）上，否则 `player as dynamic` 的调用会抛
`NoSuchMethodError`，被逐项 catch 后表现为“调优不生效”。

### 1.2 缓存容量只在建核时生效

`demuxer-max-bytes` 在 `Player` 初始化时由 `PlayerConfiguration.bufferSize`
写入，运行期再 `setProperty` 只改回读值、不改已建好的队列。因此缓存上限
必须通过建核参数设置：`bufferSize: 96MB`。

## 2. mpv 缓冲调优

建核参数（`playerProvider`）：

| 参数 | 值 | 说明 |
| --- | --- | --- |
| `bufferSize` | 96MB | ≈ 2.6Mbps 源可缓冲 5 分钟；原 256MB 会把 PSS 推到 ~600MB |
| `logLevel` | debug（仅 debug 构建） | 排障需要 mpv/ffmpeg 的 HTTP、缓存日志；release 保持 error |

`_tuneBuffering`（`player_providers.dart`，与 `playerProvider` 同文件）下发：

| 属性 | 值 | 原因 |
| --- | --- | --- |
| `cache` | yes | 网络流启用缓存 |
| `cache-on-disk` | no | 纯内存，避免 HLS 分片反复落盘 |
| `cache-secs` | 300 | 预读上限；60s 在长片里只占进度条 <1% |
| `cache-pause-wait` | 2 | 欠载后攒够 2s 再恢复；默认 1s 会立刻二次欠载，原 5s 会拖慢起播/恢复 |
| `network-timeout` | 30 | media_kit 默认 5s，弱网下频繁断连重连 |
| `demuxer-readahead-secs` | 60 | |
| `demuxer-max-bytes` / `-back` | 96MB / 32MB | 与建核参数一致 |
| `demuxer-lavf-buffersize` | 4MB | |
| `demuxer-lavf-linearize-timestamps` | yes | 时间戳重置时尽量线性化 |
| `demuxer-lavf-o` | 见下 | HLS lavf 选项 |
| `demuxer-lavf-format` | `hls`（m3u8），否则清空 | 跳过 lavf 格式探测（Kazumi 同款），非 m3u8 清空防上一集残留 |
| `stream-lavf-o` | `multiple_requests=1` | 保持连接 |

`demuxer-lavf-o` 的字符串必须**完整保留** media_kit 建核时注入的选项，并追加代理：

```
seg_max_retry=5,strict=experimental,allowed_extensions=ALL,
protocol_whitelist=[udp,rtp,tcp,tls,data,file,http,https,crypto,httpproxy],
http_persistent=1,http_multiple=1[,http_proxy=http://127.0.0.1:<port>]
```

- `httpproxy` 必须在白名单里，否则走代理时报
  `Protocol 'httpproxy' not on whitelist`，流直接打不开。
- `http_proxy` 让 HLS **分片**请求也走本地代理（见第 3 节）。

调优完成后回读 `cache-secs / cache-pause-wait / demuxer-max-bytes` 写日志，
用于确认设置真正生效。

## 3. CDN 节点优选（本地 CONNECT 代理）

`lib/core/net/cdn_proxy.dart`，单例，按需启动，监听 `127.0.0.1` 随机端口。

### 3.1 候选与选路

- 候选 IP 来自多个**独立**解析源：系统 DNS、`114.114.114.114`、
  `180.76.76.76`，以及两个加密 DoH 端点（`doh.pub`、`1.12.12.12`）；
- **DNS 污染防护（两条判据，满足其一即采信）**：
  1. **多源一致**：某 IP 被至少 2 个不同来源同时返回；
  2. **TLS 实证**：用原域名做 SNI 能握手成功（假地址不会为本站域名出示
     有效证书）。这一步是主力——实测这类源只有 114 返回真实地址，系统
     DNS / 百度 / 阿里 / DoH 全部投毒，多源一致永远凑不齐票。
  已知投毒网段（`31.13.x`、`157.240.x`、`69.63.x`、`173.252.x`、`66.220.x`、
  `108.160.x`、`0.0.0.0`）在验证前直接剔除，省掉无谓的握手超时；
- 快速探测：并行 TCP 连接各候选的**目标端口**（http 源常跑非标准端口，
  固定 443 探测会全部失败而退化成按域名直连）；
- **吞吐探测（`prefer`）**：用真实播放列表 URL，对每个候选建连（https 走
  TLS/SNI，http 明文直发）拉 64KB 数据，按 bytes/s 选最快。只比 RTT 会选中
  “延迟低但带宽差”的节点；TLS 被 RST 的“半死”节点在此阶段被淘汰；
- **不阻塞起播**：首播 `_open` 不再等待 `prefer` 结果（原实现最多等 3s）。
  `_open` 先按插件给的原地址直接 `open()`（代理转发照常），选中结果由
  后台任务 `_warmNetwork` 写入缓存，供后续连接/分片/下一次打开命中；
- 全部候选都取流失败时**清掉缓存按域名直连**，不把流量打到实测失败的 IP；
- https 与 http 源都启用优选。国内 maccms 源大量是 http，且常出现
  “https 死了、http 还活着”（实测 `v.fengbao14.com`），只优选 https 等于把
  最需要选路的那批源排除在外；
- 结果按 `host:port` 缓存 10 分钟，会话内不再被 DNS 轮换影响；连接失败时
  丢弃缓存重选一次。解析结果本身另按 host 缓存 3 分钟并做在途去重（mpv
  每个分片都会新建连接，不能每个分片都重新解析）。

### 3.2 转发

- mpv 的 `http-proxy` 指向本代理；HTTPS 走 `CONNECT`，代理解析并连接选出的
  IP 后原样转发字节。TLS 由 mpv 端到端完成，SNI/证书不受影响；
- 明文 http 目标的请求是 absolute-form（`GET http://h/p HTTP/1.1`），代理
  按优选 IP 建连后把请求行改写成 origin-form 再转发；
- 端口白名单只排除特权端口与常见危险服务端口（影视源常用非标准端口）；
- 本地播放列表场景下 `http-proxy` 置空避免回环，分片仍通过
  `demuxer-lavf-o` 里的 `http_proxy` 走代理；
- 代理同时支持把**回环地址的 absolute-form GET/HEAD** 转发给本地播放列表
  服务（只转发 127.0.0.1/localhost，不是开放代理）。原因：ffmpeg 的
  demuxer `http_proxy` 对 m3u8 本身同样生效，不转发会得到 405。

### 3.3 播放反馈闭环（卡顿换节点）

吞吐探测只反映建连那一刻。会话中途节点被限速/调度到差线路时探测不出来，
表现为反复欠载。播放器把 mpv 的 `buffering` 事件转成 `reportStall`：

- 已起播后的每次欠载计数；同一 `host:port` 在 60s 内累计 3 次 → 排除当前
  节点并重新探测选路，下一次分片请求即走新节点；
- 换节点后有 2 分钟冷却，避免抖动时反复重探；
- 用户自配代理时不反馈（流量不走本地代理，换节点无意义）。

### 3.4 死节点快速失败

同一 host 连续 2 次连接失败后在 30s 内直接回 502，避免每个分片都等满连接
超时；30s 后自动恢复重试，源恢复即能播。

### 3.5 用户自配代理

设置里配置了代理时优先使用用户代理，不启用本地优选与播放列表过滤。

### 3.6 扩展声明接管（`network`）

扩展可以在 `watch` 返回值里声明网络策略，宿主据此决定是否做上述优选。
契约见 [plugin-network-contract.md](plugin-network-contract.md)；宿主侧决策
集中在 `lib/features/player/providers/network_routing.dart`（纯函数，单测覆盖）：

| 声明 | 选路 | 代理注入 |
| --- | --- | --- |
| 未声明 / `trusted` | 多源解析 + 吞吐优选 | 是 |
| `hosts` 命中播放域名 | 用声明 IP（TLS 验证通过者） | 是 |
| `system` | 按系统 DNS，跳过污染解析与优选 | 是（分片转发需要） |
| `none` | 直连 | 否 |

- `hosts` 的验证在 `CdnProxy.adoptDeclared` 内做：逐个 IP 用原域名做 SNI
  握手，取扩展给出的顺序里第一个通过的；全部失败不写缓存，行为回到
  `resolve` 策略；
- `system` 由 `CdnProxy.useSystemDns()` 标记当前播放地址，`_pick` 对其
  直接返回 null（上游按域名建连），代理仍照常转发；
- 每次 open 前重置该标记（单例播放器，上一集的声明不延续）；
- `hosts` 验证与 `prefer` 都在后台 `_warmNetwork` 中执行，不阻塞 `open()`；
  起播瞬间按原域名/系统 DNS 连接，选中结果写入缓存后后续请求生效；
- `none` 连 `ensureStarted()` 都不调用——该源对中间人敏感或本身是 mp4 直链；
  用户显式配了代理时以用户代理为准（扩展声明不覆盖用户设置）；
- HLS 广告过滤与 `network` 无关，任何策略下都生效。
- 卡顿反馈闭环只在 `trusted` 下启用（`system`/`none` 没有宿主优选可换）。

### 3.7 扩展接口

`watch` 返回值可选的 `network` 字段由 `StreamInfo.parse` 解析，
`hasNetwork` 标记插件是否显式声明过（仅用于验收日志
`[I] [player] network: resolve=… hosts=N`）。

## 4. HLS 广告断点过滤

`lib/core/net/hls_playlist_server.dart`。

### 4.1 问题结构

片源的媒体列表形如：

```
#EXTINF:2,
/20261122/AuMaqVX5/2647kb/hls/a.ts
#EXT-X-DISCONTINUITY
#EXT-X-KEY:METHOD=NONE
#EXTINF:5,
/20261119/ODbur2pn/hls/ad1.ts        ← 广告段，时间戳从 0 开始
...
#EXT-X-DISCONTINUITY
#EXT-X-KEY:METHOD=AES-128,URI="/20261122/.../key.key"
#EXTINF:2,
/20261122/AuMaqVX5/2647kb/hls/b.ts
```

FFmpeg 的 HLS demuxer 不处理 `#EXT-X-DISCONTINUITY`（Trac #5419），广告段的
时间戳归零会被当成“播放重置”，mpv 跳回开头。

### 4.2 过滤规则

1. 预取主列表 → 第一个变体 → 媒体列表（带原有 Referer/UA）。预取 https
   列表时优先走本地 CDN 代理：部分源的系统 DNS 解析极不稳定（真机实测
   ppqrrs.com 连拉 5 次仅 1 次成功，失败时 6s 解析不出 IP），代理自带
   DNS 兜底与节点优选，失败再回退直连；
2. 统计所有分片 URL 的目录，**占比 ≥90% 的目录视为正片**；其余目录的分片
   （广告）连同 `#EXT-X-DISCONTINUITY`、`METHOD=NONE` 一起剔除；
3. 相对 URL（分片、AES key、`EXT-X-MAP`）全部改写成绝对 URL；
4. 安全兜底：目录占比不足 90%（多段拼接的正片）或过滤后分片少于一半时
   **不处理**，回退原始地址；
5. 过滤/镜像结果缓存 5 分钟（「无需中继」的负缓存 1 分钟），同时记录
   EXTINF 总时长；`peek()` 同步查缓存，命中时 `_open` 直接使用本地列表
   与真实总时长；
6. **无广告也镜像**（真机实测：mpv 自己拉列表要拉两遍——lavf 探测 +
   HLS demuxer 各一遍，每遍含 302 与两次 TLS 握手，高 RTT 链路上吃掉
   ~6.5s）：宿主只拉一次，相对地址全部改写为绝对地址后交给本地服务；
7. **有界等待**：`_open` 先查 `peek()` 缓存，未命中则 await `prepare`
   最多 6s；超时先按原始地址起播，后台 `_warmPlaylist` 共享同一请求继续
   完成并缓存，下次打开/重开命中本地列表；
8. **纯镜像列表 seek 不重开**：只有摘过广告段的过滤列表才需要重开流
   （`PreparedHls.filtered` 标记），镜像列表时间轴与原始一致，走普通
   mpv seek。

### 4.3 本地提供

- 过滤/镜像后的媒体列表由本地 HTTP 服务提供，mpv 打开
  `http://127.0.0.1:<port>/<id>.m3u8`；镜像模式下相对分片地址已全部
  改写为绝对地址（否则 mpv 会相对 127.0.0.1 解析而 404）；
- **必须再包一层主列表**（`#EXT-X-STREAM-INF`）指向媒体列表：mpv 只凭
  `STREAM-INF` 判定 HLS，直接给媒体列表会被当成普通播放列表逐条播放，
  每个分片都会“打开失败”；
- 分片是绝对 https 地址，通过 `http_proxy` 继续走 CDN 优选代理；
- 直播列表（无 `ENDLIST` 且非 VOD）镜像会冻结，不中继，回退原始地址。

## 5. seek 交互

### 5.1 交互模型

- 拖动/点击只更新**预览**，松手才真正 seek 一次（避免连续 seek 打乱
  HLS demuxer）；
- 全屏进度条的手势区域只覆盖**轨道**，不包含左右时间文字——否则点击坐标
  按整行宽度算比例，越靠边偏差越大；
- 松手瞬间进度条直接停在目标位置（乐观值），等播放器到位或超时后交还真实
  位置，避免“滞空”。

### 5.2 过滤列表下的 seek：重开流

旧版 ffmpeg 的 HLS seek 在本地**过滤**列表上会**丢 seek 或推错时间轴**（日志中
可见 seek 到 A 秒后位置弹回 B 秒）。因此本地过滤列表（`PreparedHls.filtered`）
场景不再调用 mpv seek，而是以目标位置重开同一条流（列表已在本地，重开快、
状态干净）；暂停状态下保持暂停。无广告的纯镜像列表时间轴与原始一致，走普通
mpv seek。

### 5.3 无黑屏

重开前用 `player.screenshot(format: 'image/jpeg')` 截下当前帧，盖在视频区：

- 新流位置推进到**目标 +0.3s**（帧确实在上屏）后撤除；
- 暂停场景没有位置推进，700ms 兜底；
- 撤除时 180ms 淡出（`AnimatedSwitcher`）与新画面交叉过渡。

### 5.4 时间轴夹紧

- 展示总时长固定为过滤列表的 EXTINF 之和（`displayDuration`）；
- 展示位置不超过总时长（`displayPosition`），落库进度同样受控；
- seek 目标夹在 `[0, 总时长-10s]`，避免拖到片尾触发 demuxer 的 EOF 边界；
- 历史续播位置接近片尾（< 总时长-60s）时从头播。

## 2.1 起播关键路径

`_open` 只保留一次有界（6s）的本地预取，其余预处理全部移出：

1. 等待 `playerTuningProvider`（上限 4s）；
2. 重置代理 DNS 策略；查 `HlsPlaylistServer.peek()` 缓存（同步，零等待）；
   未命中时 await `prepare()` 最多 6s——宿主拉一次 m3u8 并经本地服务交给
   mpv（见 4.2），避免 mpv 自己拉两遍；
3. `_applyProxy` 下发 `http-proxy` / `demuxer-lavf-o` / `demuxer-lavf-format`；
4. `player.open()`（15s 超时）；
5. `open` 成功后并发启动后台 `_warmNetwork`（CDN 优选）与 `_warmPlaylist`
   （预取超时时的兜底续跑），不阻塞起播。

以下操作已移出关键路径：

- **https 失效降级（`_downgradeToHttpIfDead`）**：只在 `retryPlayback` 路径
  探活；首播不为它等两次 6s 探活。https 死了的源先直接打开失败，用户点
  重试即自动换成 http 地址；
- **CDN 吞吐优选 `prefer`**：后台完成，首播按原域名直连；流量仍经本地代理
  转发，命中缓存后后续连接用优选节点；
- **HLS 列表预取 `prepare`**：只在关键路径等一次（有 6s 上限）；超时则先播
  原始地址，后台继续完成并缓存，下次打开命中本地列表。

## 6. 排障日志

debug 构建打开 `MPVLogLevel.debug`，并订阅 `player.stream.log` 过滤
`http/hls/cache/connection/ffmpeg` 关键字；每 5 秒采样一次：

```
[player] cache pos=3495s dur=8141s demuxer-cache-time=3543s
         cache-buffering-state=100 paused-for-cache=no
         volume=100 mute=no aid=1 ao=opensles
```

关键行：

| 标签 | 含义 |
| --- | --- |
| `[hlsfilter] filtered ... (8141s)` | 播放列表已过滤并记录真实总时长 |
| `[hlsfilter] mirrored ... (2766s)` | 无广告列表已镜像到本地并记录总时长 |
| `[cdnproxy] prefer host -> ip (xxxKB/s of n/m)` | 吞吐探测选中的节点 |
| `[cdnproxy] host: dropped N unconfirmed ip(s)` | 交叉验证丢弃单源地址（疑似污染） |
| `[cdnproxy] host:port -> ip (declared, n/m)` | 采用扩展声明的 IP（TLS 验证通过 n 个） |
| `[cdnproxy] host:port: system DNS (extension declared)` | 扩展声明按系统 DNS 直连 |
| `[player] network: resolve=… hosts=N` | 插件声明了 `network`；未声明的插件不打印 |
| `[cdnproxy] no IP agreed ... suspect dns poisoning` | 全部候选无多源一致，按域名直连 |
| `[cdnproxy] all N candidate(s) failed, fall back to direct` | 所有节点取流失败，清缓存直连 |
| `[cdnproxy] stall xN on host:port, reselect (drop ip)` | 卡顿反馈触发换节点 |
| `[cdnproxy] fast-fail host` | 死节点快速失败 |
| `[cdnproxy] local forward ...` | 本地播放列表请求经代理转发 |
| `[player] seek Xs (from Ys, total Zs)` | seek 目标与实际起跳位置 |
| `[player] reopen @ Xs` | 过滤列表下以目标位置重开流 |
| `[player] retry in place` | 错误页重试就地重开（https 失效降级在此路径探活） |
| `[player] background network warm failed` / `background playlist warm failed` | 后台预热失败（不影响起播） |
| `cache underrun / cache recovered` | 是否发生缓存欠载 |
| `[hlsfilter] fetch ... failed (proxy)` | 代理预取播放列表失败（会回退直连） |

起播看门狗 30s：慢 CDN 首片（TLS + 拉流）实测可超过 20s，20s 会在慢链路上
误杀正常起播；30s 内无首帧才判失败。失败时先自动重开 2 次（每次重开重新
挂 30s 看门狗），仍无首帧才显示「起播超时，请重试」。部分源 CDN 时通时断
（真机实测同一地址 5 次里 1 次能通），自动重试比让用户手点更容易成功。

release 构建不输出以上调试日志。

## 7. 已知边界

- 广告过滤依赖“广告段在另一个目录”这一结构；占比 <90% 时不处理；
- 旧版 ffmpeg 的 HLS 时间轴问题无法从播放器侧根治，只能靠夹紧展示、
  重开流规避；
- 本地代理支持 https（CONNECT）与 http（absolute-form）两类源；
- 图片加载（`IOFileService`）复用同一套交叉验证解析，但**只对已知/曾失败的
  污染域名生效**：默认仍按系统 DNS 直连，其它图床的解析与 CDN 就近调度不受
  影响；失败一次后该域名才纳入可信 IP 直连（SNI/证书仍按域名）；
- 双连接预取（`http_multiple`）保留，实测不影响 seek 稳定性，且能提升弱网
  下的预取速度。

## 8. 文件与测试

| 文件 | 职责 |
| --- | --- |
| `lib/core/net/cdn_proxy.dart` | 本地 CONNECT 代理、多 DNS 候选、吞吐探测、回环转发、扩展声明 IP |
| `lib/features/player/providers/network_routing.dart` | 按扩展 `network` 声明决定选路动作（纯函数） |
| `lib/core/net/hls_playlist_server.dart` | 播放列表预取/过滤/本地服务、总时长解析 |
| `lib/features/player/providers/player_providers.dart` | mpv 调优、代理接入、seek/重开/冻结帧、时间轴夹紧 |
| `lib/features/player/widgets/player_seek_bar.dart` | 竖屏进度条（松手提交） |
| `lib/features/player/widgets/player_ctrl_row.dart` | 控制行（播放/选集/倍速/全屏） |
| `lib/features/player/widgets/player_immersive_controls.dart` | 全屏进度条（轨道手势 + 松手提交） |
| `lib/features/player/widgets/player_video_area.dart` | 冻结帧覆盖层 |

测试：`test/core/net/cdn_proxy_test.dart`（DNS 报文、authority 解析、污染判据、
卡顿反馈）、`test/features/player/network_routing_test.dart`（网络声明 → 选路动作）、
`test/core/net/hls_playlist_test.dart`（广告过滤、安全兜底、总时长）、
`test/extension/stream_info_test.dart`（`network` 字段解析）、
`test/features/player/player_seekbar_test.dart`（缓冲层与已播层渲染）。
