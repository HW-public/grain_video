# 扩展网络声明契约：`watch` 返回值 `network` 字段

**版本**：v1
**状态**：已实现（宿主 v1 起生效）
**适用范围**：`watch` 导出函数的返回值
**兼容性**：`network` 字段**完全可选**。不返回时宿主使用默认策略（`trusted`），现有插件无需任何改动。

---

## 1. 背景

宿主的播放链路内置了一套 CDN 节点优选：

- 对播放域名做多源解析（系统 DNS + 114 + 百度 + 两个 DoH 端点）；
- 剔除被 DNS 污染的假地址（多源一致 + TLS 握手实证两条判据）；
- 用真实分片测吞吐，选最快的节点并缓存 10 分钟；
- 播放中若反复欠载，反馈换节点。

这套逻辑对多数源有效，但每个源的网络特性不同。扩展最了解自己的源，因此提供 `network` 字段让扩展**声明**需求。

**扩展不做、也不能做网络探测。** 沙箱只提供 `grain_http_request`（按 URL 发请求，底层走宿主 Dio + 白名单），没有 socket、没有 DNS 解析接口、不能指定 IP 连接、不能自定义 TLS。因此契约只承载**声明性数据**，执行全部由宿主完成。

---

## 2. 字段定义

`watch` 返回 JSON 的顶层新增可选对象 `network`：

```json
{
  "url": "https://svip.example.com/20261103/xxx/index.m3u8",
  "headers": { "Referer": "https://www.example.com/" },
  "network": {
    "resolve": "trusted",
    "hosts": {
      "svip.example.com": ["216.180.234.222", "216.180.232.206"]
    }
  }
}
```

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `network` | object | 否 | 整个对象可省略 |
| `network.resolve` | string | 否 | 节点解析策略，见 2.1。省略或无法识别时视为 `"trusted"` |
| `network.hosts` | object | 否 | 域名 → IPv4 数组。仅在扩展明确知道可用 IP 时提供，见 2.2 |

### 2.1 `resolve` 取值

`resolve` **只决定节点解析与代理注入，不决定 HLS 广告过滤**（见 3 节）。

| 值 | 节点解析 | 代理注入 | 适用场景 |
| --- | --- | --- | --- |
| `"trusted"`（默认） | 多源交叉验证 + TLS 实证 + 吞吐优选 | 注入本地优选代理 | 大多数源；域名可能被污染时 |
| `"system"` | 跳过优选与污染解析，按域名交给系统 DNS | 注入本地优选代理（仅用于承载 HLS 过滤后的分片转发） | 域名干净，优选反而选错节点或拖慢起播 |
| `"none"` | 同上，跳过优选 | **不注入任何代理** | 源对中间人/TLS 指纹敏感，或本身是 mp4 直链（列表预取也直连） |

**关键约束**：

- `system` 和 `none` 只影响「如何把域名变成连接」，**不影响广告过滤**；
- `none` 不注入代理，但宿主仍会做 HLS 广告过滤（过滤结果是交给 mpv 的本地播放列表地址，不需要代理；分片直连）；
- 无法识别的 `resolve` 值一律按 `"trusted"` 处理，不报错。

### 2.2 `hosts` 语义（experimental）

```json
"hosts": { "播放域名": ["ip1", "ip2"] }
```

- 键：**播放域名**（不含 scheme、不含端口），必须与 `url` 的主机一致才会被采用；
- 值：IPv4 地址数组，按优先级排列；
- **宿主会对每个 IP 做 TLS 握手验证**（SNI = 原域名、校验证书）。验不过的丢弃；
- 验证通过的 IP **优先使用**——扩展比 DNS 更了解自己的源；
- 全部 IP 都验不过时，回退到 `resolve` 指定的策略，不影响播放；
- 与 `resolve` 的关系：`hosts` 命中的域名直接采用验证通过的 IP，不再走 `resolve` 的解析；`hosts` 未命中或全部失败时按 `resolve` 处理；
- **例外**：`resolve` 为 `"none"` 时 `hosts` 不生效——`none` 表示连本地代理都不注入，也就没有「固定 IP 建连」的通道。需要固定 IP 就用 `trusted`（默认）或 `system`。

**警告：不要写死会变化的 IP。** IP 随时可能变，写死会让插件成为新的故障源。只有当「该源长期使用固定 IP」或「DNS 解析完全不可用」时才填这个字段。

**现状**：宿主已实现，声明 IP 经 TLS 验证后即被采用（`resolve = "none"` 除外，见上）。

---

## 3. HLS 广告过滤（与 `network` 无关）

宿主对 m3u8 会做广告段过滤：部分源的播放列表在正片中间插入了带 `#EXT-X-DISCONTINUITY` 的广告段，直接交给 ffmpeg 会导致时间轴重置、mpv 跳回开头。这是**已知 bug 的修复**，不是可选优化。

因此：

- **过滤在所有 `resolve` 取值下都生效**（除非 `url` 不是 m3u8）；
- `none` 只意味着分片不经代理，过滤后的本地播放列表仍然提供；**预取列表本身也直连**（不经本地代理），与「无中间人」的语义保持一致；
- 扩展**不需要也无法**通过 `network` 关闭过滤。

---

## 4. 宿主侧行为（供理解，扩展无需实现）

宿主读取顺序（已实现）：

1. `StreamInfo.parse()` 解析 `network`；缺省 `resolve = "trusted"`、`hosts = {}`；无法识别字段静默忽略（保证老插件与新宿主、新插件与老宿主都能工作）；
2. `resolve = "none"` → 直接跳到第 4 步（不验证 `hosts`、不注入代理）；
3. 若 `hosts` 包含当前播放域名：对列出的 IP 做 TLS 验证，用第一名通过的 IP 建连；全部失败则回到 `resolve` 策略（验证在后台 `_warmNetwork` 中执行，不阻塞首播 `open()`，验证通过后写缓存供后续连接使用）；
4. 否则按 `resolve`（`prefer` 优选同样在后台执行，不阻塞首播）：
   - `trusted`：`CdnProxy.prefer()` 优选 + 注入代理；
   - `system`：跳过 `prefer()` 与污染解析，代理按域名直连；仍注入代理用于分片转发；
   - `none`：不调用 `ensureStarted()`，不注入任何代理；用户已在设置里自配代理时以用户代理为准（扩展声明不覆盖用户设置）；
5. `_downgradeToHttpIfDead`（https 失效降级 http）只在**错误页重试**路径上探活启用——与解析无关，纯探活；首播不再为它阻塞；
6. HLS 广告过滤在所有策略下都生效（见第 3 节）；宿主会把 m3u8 拉一次（无广告也镜像）并经本地服务交给 mpv，避免 mpv 拉两遍；预取限时等待（6s 上限），超时先播原始地址、后台继续并缓存；
7. 任何策略失败都记录日志并回退，不会导致黑屏。

**宿主版本兼容**：

- **实现了本契约的宿主**（当前版本起）：按上述规则工作；插件不返回 `network` 时行为与旧版完全一致。
- **更老的宿主**：`network` 被 `StreamInfo.parse()` 静默忽略，行为等同 `trusted`。插件加了字段不会报错，但也不生效。

---

## 5. 各语言实现示例

### 5.1 TypeScript / AssemblyScript（PDK）

现有插件在 watch 任务里直接拼 JSON 字符串。只需追加字段：

```ts
class WatchTask extends Task {
  url: string;

  constructor(url: string) {
    super();
    this.url = url;
  }

  step(): string | null {
    if (this.url.length == 0) {
      return this.fail("plugin", "watch url required");
    }
    // 只声明需求。不确定就整体省略 network（等同 trusted）。
    return '{"url":' + jsonQuote(this.url) +
           ',"network":{"resolve":"trusted"}' +
           '}';
  }
}
```

带固定 IP（experimental）：

```ts
return '{"url":' + jsonQuote(this.url) +
       ',"network":{"resolve":"trusted",' +
       '"hosts":{"svip.example.com":["216.180.234.222","216.180.232.206"]}}' +
       '}';
```

**判断规则（写插件时照这个走）**：

```
这个源的播放域名用系统 DNS 能正常打开吗？
├─ 能，且当前播放正常      → 不写 network（默认 trusted 也可以）
├─ 能，但优选后变慢/失败   → resolve: "system"
├─ 源对代理/TLS 中间人敏感 → resolve: "none"
└─ 不能（域名被污染）
   ├─ 知道长期稳定的 IP    → resolve + hosts（先验证）
   └─ 不知道              → 不写（让宿主 trusted 去处理）
```

### 5.2 Rust

```rust
fn result(src: &str) -> Value {
    json!({
        "url": src,
        "headers": {
            "Referer": format!("{}/", base()),
            "User-Agent": UA,
        },
        "network": { "resolve": "trusted" },
    })
}
```

---

## 6. 验收

宿主已实现。打开控制台日志构建（`--dart-define=GRAIN_LOG_CONSOLE=true`），进入播放页应看到：

```
[I] [player] network: resolve=trusted hosts=1
```

- 该行只在插件返回了 `network` 时出现；未返回 `network` 的插件不打印（表示使用默认策略）。
- 声明了 `hosts` 且验证通过时，还会看到：
  `[I] [cdnproxy] svip.example.com:443 -> 216.180.234.222 (declared, 2/2)`

---

## 7. 变更记录

| 版本 | 变更 |
| --- | --- |
| v1 草案 | 初稿。`none` 捆绑关闭 HLS 过滤；`hosts` 与 trusted 冲突时以 trusted 为准 |
| v1 定稿 | 修正：`resolve` 只决定解析与代理注入，HLS 过滤独立且始终生效；`hosts` 改为「TLS 验证通过的优先使用」；补充老宿主静默忽略的兼容说明 |
| v1 实现 | 宿主按本契约落地；补充 `none` 下 `hosts` 不生效（无代理通道）与两条验收日志 |
| v1 修订 | 起播关键路径去阻塞（对齐 Kazumi）：`hosts` 验证 / `prefer` / HLS 预取 / https 降级探活不再阻塞 `open()`，转为后台预热或重试路径 |
