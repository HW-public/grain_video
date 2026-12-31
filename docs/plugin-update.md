# 插件更新机制

> 状态（2026-12-23）：**已实施**——宿主侧安全替换 + 在线更新服务 + 验签测试；
> 插件分发仓库（grain_plugins）已建并按版本 tag 发布 Release 清单；
> 扩展管理页/扩展仓库页（待更新列表、更新药丸、进度与错误提示）已上线，
> 代码见 `lib/features/extensions/`。
> 相关：`lib/extension/plugin_manager.dart`、`lib/extension/plugin_updater.dart`、
> `lib/extension/plugin_release.dart`。

## 已实施

- `PluginManager.installBytes`：`.tmp` 写入 → 旧文件改 `.bak` → 换入 → 装载验证
  → 成功删 `.bak`；装载失败回滚（旧文件与旧实例保持可用）。`importPlugin`
  改为读取字节后走同一路径（修复了「先覆盖后验证」缺陷）。
- `PluginUpdater`：拉清单 → 下载 → sha256 + Ed25519 验签（消息
  `{package}|{version}|{sha256}`，公钥内置 `defaultPublicKeyHex`）→ 安全替换。
- 版本比较与待更新筛选（`compareVersions` / `pendingFromVersions`）。
- 插件下架与卸载：清单 `delisted[]`（`package`/`name`/`reason`）经
  `PluginManifest.fromJson` 解析（旧清单无该字段时为空表，不会误伤已装插件）。
  扩展管理对已装的下架插件显示珊瑚红「vX · 已下架」与描边「卸载」药丸
  （手机/iPad/桌面三端同卡片规则），点「卸载」弹危险确认框
  （`showAppConfirmDialog(danger: true)`，标题「卸载扩展？」），确认后走
  `removePlugin`（释放实例 + 删文件 + `_sync`）并提示「已删除」；下架插件
  不再提示更新，扩展仓库列表也不再展示。下架记录由 grain_plugins 仓库根
  `delisted.json` 生成进清单（`build_dist.sh`），下架插件本身不再构建/签名。
- 测试：验签正/负例、篡改拒绝、版本比较、损坏更新回滚、
  清单 `delisted[]` 解析（含缺省/类型错误）、下架卸载确认流程、
  真实清单端到端验签（本地 dist）。

## 分发清单（grain_plugins 仓库）

```json
{"schema":1,"generatedAt":"...","plugins":[
  {"package":"360zy.com","name":"360资源","version":"v0.0.2",
   "site":"360zy.com","impl":"rust",
   "file":"plugin_360zy_rust.wasm",
   "url":"https://github.com/HW-public/grain_plugins/releases/download/<tag>/plugin_360zy_rust.wasm",
   "sha256":"<hex>","signature":"<hex>"}],
 "delisted":[{"package":"qqys01.com","name":"千千影视","reason":"站点域名失效"}]}
```

- `site` = 内容源（UI 分组维度）；`impl` = 语言实现；`package` = 实现唯一 ID
  （安装/更新按它匹配）。同站点多语言实现共存，宿主用
  `PluginUpdater.groupBySite` 归组呈现。
- 仓库布局：`plugins/<插件>/<语言>/`（如 `plugins/360zy/{rust,ts}/`），
  `build_dist.sh` 按语言分别构建为 `plugin_<name>_<impl>.wasm`。

- 清单地址：`https://github.com/HW-public/grain_plugins/releases/latest/download/manifest.json`
- 签名消息：UTF-8 `{package}|{version}|{sha256}`（Ed25519，公钥 `keys/public.hex`）
- 发布：grain_plugins 打 `v*` tag → CI 构建、签名、`gh release create`。
- 私钥只存本地 `C:/Users/WH/.grain/plugin-signing.pem` 与 GitHub secret
  `PLUGIN_SIGNING_KEY`（PEM 全文），绝不入库。

## 后续可选

1. 插件将来引入配置/存储时，更新须保留数据（按 package 隔离的 KV）。当前插件无持久化状态，暂无需处理。

## 明确不做

- 第二套插件格式/兼容层（架构铁律 1）
- 自动静默更新（必须用户确认）
- 从任意 URL 直接安装（只认清单来源或本地文件导入）
