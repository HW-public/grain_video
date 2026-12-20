# 禾禾影视（grain_video）

基于 Flutter 的跨平台追番/影视聚合应用，采用 WASM 插件沙箱接入内容源。
支持 Android 与 Windows，插件可由多种语言编写。

## 功能

- **首页聚合**：继续观看轮播（含追更「有更新」提醒，进首页自动刷新）、
  按扩展分区的「最近更新」（每源独立懒加载，各自瀑布流）
- **搜索**：跨插件聚合搜索、源主页（单源最新 + 分页）、搜索历史
- **播放页（详情页已并入，竖屏按 Figma 320:13366）**：视频 + 条目标题/
  当前集副标、收藏/批量下载/分享、选集 4 列网格（20 集分组、正倒序、
  已看进度条与已下载角标、当前集自动定位）、简介（3 行可展开）；
  播放/缓冲/未加载三段进度；media_kit 单例、双击/长按/滑动全套手势
  （首启引导浮层）、锁屏、画面比例三态、播放设置弹层（倍速 + 下一集预载，
  Figma 320:11203）、断点续播、横屏沉浸控制
- **下载管理**：HLS（含 AES-128 加密源）/ 直链双引擎、断点续传、
  暂停/续下、半成品试播、完成系统通知（Android）
- **扩展**：管理页（更新/左滑删）+ 仓库页（Ed25519 验签安装），
  插件为 `.wasm` 二进制，任意语言可写
- **我的**：历史/收藏/追番/下载四入口，外观（三色系 × 亮暗 × 字号）、
  网络代理（HTTP/SOCKS5 全局生效）、缓存清理、运行日志（错误级落盘 +
  导出）、帮助中心（搜索/分类/FAQ 手风琴）、问题反馈、应用内自升级（按设备 ABI 自动选包）

## 插件体系（核心架构，唯一线路）

本项目采用 **WASM 插件体系**，不设其他兼容线路：

- **任意语言可写插件**——只要能编译到 WebAssembly（Rust / Go / TinyGo /
  AssemblyScript / C / C# / Zig……），无单一语言绑定
- 插件 = `.wasm` 二进制 + 内嵌元数据（custom section），装载即读元数据，零执行
- 宿主经 [grain_engine](https://github.com/HW-public/grain_engine)
  （grain_wasm / wasmtime FFI）装载；插件仅能调用宿主显式暴露的能力
  （http / xpath / crypto / log），线性内存隔离 + 燃料（指令数）上限，
  沙箱为 VM 级硬保证
- 插件分发：[grain_plugins](https://github.com/HW-public/grain_plugins)
  的**版本 Release**（`v*` tag，`manifest.json` + wasm 附件）；宿主拉
  `releases/latest/download/manifest.json` 自动跟随最新正式版本，经 GitHub
  加速镜像链下载，逐源短超时；校验 sha256 + Ed25519 签名后才安装
- Android 端 wasm 原生库构建见 [android/README.md](android/README.md)

## 技术栈与架构

Flutter 3.32 / Dart ^3.8 · riverpod 3 · drift（SQLite）· media_kit ·
dio · flutter_i18n · go_router

```
lib/
├── main.dart                 # 入口：启动页真进度预载 → HeHeApp
├── app.dart / app_shell.dart # MaterialApp.router + 壳（底导/升级检查）
├── core/                     # 无业务依赖的基础层
│   ├── exceptions/           # sealed 异常体系 + 用户文案分层
│   ├── services/             # 日志（错误级落盘）/代理/下载网关/通知
│   ├── settings/             # AppSettings + SettingNotifier 基类
│   ├── theme/                # 设计 token + 亮暗 ThemeData
│   └── widgets/              # 共享组件（卡片/骨架屏/对话框/底导…）
├── data/db/                  # drift 数据库（schema v4）+ 仓库层
├── extension/                # 插件管理器（grain_engine 应用侧封装）
└── features/<x>/             # home/search/detail/player/downloads/extensions/me
assets/l10n/                  # flutter_i18n JSON 词条（中/英）
```

分层由 `tool/check_imports.dart` 强制：core ← data/extension ← features，
features 之间禁止互引（跨模块经 core 网关）。

**工程约定**：异常三层处理（L1 用户界面 / L2 日志留痕 / L3 注释忽略）；
错误经 `AppException.wrap` 类型化后分派用户文案；drift 迁移配历史
DDL 快照测试；宿主日志内存环 + 错误级落盘，「我的 → 运行日志」可查可导。

## 开发

引擎（grain_engine）不发布 pub，通过 GitHub Release 产物分发：

```bash
# 首次或引擎版本更新后：拉取引擎到 .deps/（版本见 .engine-version）
bash tool/fetch_engine.sh
flutter pub get

# 运行
flutter run -d windows          # Windows 桌面（窗口自动 1080x720 居中）
flutter run -d <device-id>      # Android 模拟器/真机

# 门禁（提交前全跑）
dart format lib test
flutter analyze
dart tool/check_imports.dart
flutter test
```

本机 flutter 命令前缀 `FLUTTER_GIT_SKIP_FETCH=1`；
Gradle 镜像：全局 `init.d/mirrors.gradle` 已配。

## 发布

打 `v*` tag 推送即触发 release 工作流：构建签名 APK
（arm64-v8a / armeabi-v7a / x86_64 三个 ABI 分包 + 通用包）并创建
GitHub Release；wasm 原生库由 grain_engine 插件模块随包分发
（`grain_engine/android/src/main/jniLibs/`，16KB 页大小对齐），无需额外下载。
应用内升级直接读 GitHub `releases/latest` API（镜像链优先、官方兜底），
按设备 ABI 自动选包；静默检查缓存 12h，手动「检查更新」强制刷新。
Release body 首行加 `[force]` 为强制更新。

Release 正文与构建解耦：正文写在仓库 `release-notes/<tag>.md`（随代码提交、
可回溯），发布后在 Actions 运行 `Update release notes`（填 tag）即可写入，
不重新构建；发布流程本身只用 `generate_release_notes` 兜底。
仓库 Secrets：`KEY_PROPERTIES` / `KEYSTORE_JKS`（均为 base64）。

## 签名

- keystore 位置：`android/app/grain_video.jks`（**不入库**，已在 .gitignore）
- 口令机制：`android/key.properties` 引用 keystore 路径与密码（**不入库**）
- 密码问用户，勿写入任何文档或代码
