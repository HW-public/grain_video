<p align="center">
  <img src="https://github.com/HW-public/grain_video/raw/main/assets/brand/icon_legacy.png" width="120" alt="禾禾影视 Logo" />
</p>

<h1 align="center">禾禾影视（grain_video）</h1>

<p align="center">跨平台追番 / 影视聚合播放器，基于 Flutter 与 WASM 插件沙箱构建。</p>

<p align="center">
  <strong>简体中文</strong> | <a href="README.en.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/HW-public/grain_video/releases/latest"><img src="https://img.shields.io/github/v/release/HW-public/grain_video?display_name=tag&sort=semver" alt="Release" /></a>
  <a href="https://github.com/HW-public/grain_video/actions/workflows/dart.yaml"><img src="https://github.com/HW-public/grain_video/actions/workflows/dart.yaml/badge.svg" alt="CI" /></a>
  <img src="https://img.shields.io/badge/platform-Android%20%7C%20Windows-3ddc84" alt="Platform" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-blue.svg" alt="License: GPL-3.0" /></a>
</p>

## 简介

禾禾影视把内容源抽象为可插拔的 WASM 扩展：App 本体负责聚合、搜索、播放与下载管理，扩展负责具体站点的数据解析。扩展运行在与宿主隔离的 WebAssembly 沙箱中，只能调用宿主显式开放的 HTTP、XPath、加密等能力。

支持 **Android** 与 **Windows** 桌面端，适配手机、平板与宽屏窗口。

## 界面预览

<p align="center">
  <img src="https://github.com/HW-public/grain_video/raw/main/docs/screenshots/home.png" width="240" alt="首页聚合" />
  <img src="https://github.com/HW-public/grain_video/raw/main/docs/screenshots/search.png" width="240" alt="跨扩展搜索" />
  <img src="https://github.com/HW-public/grain_video/raw/main/docs/screenshots/player.png" width="240" alt="播放页" />
</p>
<p align="center">
  <img src="https://github.com/HW-public/grain_video/raw/main/docs/screenshots/extensions.png" width="240" alt="扩展管理" />
  <img src="https://github.com/HW-public/grain_video/raw/main/docs/screenshots/repository.png" width="240" alt="扩展仓库" />
  <img src="https://github.com/HW-public/grain_video/raw/main/docs/screenshots/me.png" width="240" alt="我的" />
</p>

> 截图取自 Android 真机（v1.0.3），均为 App 实际运行画面。

## 快速开始

### 下载安装

前往 [Releases](https://github.com/HW-public/grain_video/releases/latest) 下载最新版本：

| 安装包后缀 | 适用设备 |
| --- | --- |
| `android-arm64-v8a.apk` | 绝大多数近年的安卓手机与平板（推荐） |
| `android-armeabi-v7a.apk` | 老款 32 位 ARM 设备（引擎内置 Pulley 解释器运行扩展） |
| `android-x86_64.apk` | x86 架构安卓模拟器或设备 |
| `android-universal.apk` | 不确定设备架构时选择，包含全部 ABI |

Windows 端可从源码构建运行（见下文「开发者指南」）。

### 安装扩展

App 首次启动默认不包含内容源。打开 **「我的 → 扩展管理 → 安装扩展」**，可从 [grain_plugins](https://github.com/HW-public/grain_plugins) 或本地 `.wasm` 文件安装扩展。从仓库安装前会校验 Ed25519 签名与 SHA-256，本地导入的文件则只做装载验证。

## 核心特性

- **分类片源与搜索**：首页「推荐 / 电影 / 综艺」分类 Tab 按扩展顺序逐源加载（每源每次 10 条，触底追加，取尽换下一源），跨扩展聚合搜索，追更自动提醒
- **WASM 插件沙箱**：扩展以 WebAssembly 二进制分发，线性内存隔离 + 执行时间中断 + 内存上限，异常不会拖垮宿主
- **完整播放体验**：选集、倍速、断点续播、画面比例、锁屏、亮度/音量手势与横屏沉浸控制
- **离线下载**：支持 HLS（含 AES-128）与直链，断点续传、暂停/续下与半成品试播
- **个性化外观**：多套主题色、明暗模式与字号调节，支持全局网络代理
- **应用内自升级**：自动匹配设备 ABI 选包，支持普通更新与强制更新提示

## 技术栈与架构

Flutter 3.50.1 / Dart ^3.8.0 · Riverpod · Drift (SQLite) · media_kit · dio · go_router · flutter_i18n

```text
lib/
├── main.dart / app.dart     # 入口、预载与 MaterialApp.router
├── app_shell.dart           # 一级页壳（底导 / 宽屏 Rail、升级检查）
├── core/                    # 无业务依赖的基础层（主题、异常、升级、共享组件）
├── data/                    # Drift 数据库与仓库层
├── extension/               # grain_engine 应用侧封装（装载、调用、日志）
└── features/<x>/            # home / search / player / downloads / extensions / me / onboarding
```

分层约束由 `tool/check_imports.dart` 强制：`core ← data / extension ← features`，feature 之间禁止互相引用。引擎与分发仓库：

- [grain_engine](https://github.com/HW-public/grain_engine)：WASM 运行时与 Flutter 绑定（wasmtime 51）
- [grain_plugins](https://github.com/HW-public/grain_plugins)：扩展开发模板、仓库与版本分发

更多设计细节见 `docs/` 目录：

| 文档 | 内容 |
| --- | --- |
| [架构约定](docs/architecture.md) | 模块分层、依赖矩阵、命名与测试约定、架构铁律 |
| [播放网络与缓冲链路](docs/player-playback-pipeline.md) | mpv 缓冲调优、CDN 节点优选、HLS 断点过滤、seek 与排障 |
| [扩展网络声明契约](docs/plugin-network-contract.md) | `watch` 返回值 `network` 字段（`resolve` + `hosts`）规范 |
| [插件更新机制](docs/plugin-update.md) | 安全替换、在线更新服务、签名校验与分发清单 |
| [交互与动效优化方向](docs/interaction-motion.md) | 动效 token、组件策略、场景编排与降级门控 |

## 常见问题与反馈

- **帮助中心**：App 内「我的 → 关于 → 帮助中心」，支持关键词搜索、分类筛选与常见问题解答
- **问题反馈**：App 内「我的 → 关于 → 问题反馈」，或直接在 [Issues](https://github.com/HW-public/grain_video/issues) 提交（附上设备型号、系统版本与相关日志）

## 开发者指南

### 环境准备

- Flutter **3.50.1**（Dart ^3.8.0）
- Android：JDK 17、Android SDK（compileSdk 36 / NDK 28）
- Windows：Visual Studio 2022 桌面开发工具链

```bash
# 1. 拉取引擎产物到 .deps/（版本见 .engine-version）
bash tool/fetch_engine.sh
flutter pub get

# 2. 运行
flutter run -d windows
flutter run -d <device-id>

# 3. 提交前门禁
dart format --output=none --set-exit-if-changed lib test
flutter analyze lib test
dart run tool/check_imports.dart
flutter test
```

### 构建与发版

```bash
flutter build apk --release --split-per-abi
```

推送 `v*` tag 会触发 `.github/workflows/release.yml`，自动构建签名分包与通用包并创建 GitHub Release；正文取自 `release-notes/<tag>.md`（首行加 `[force]` 即标记为强制更新）。签名文件 `android/key.properties` 与 keystore 不入库。

## 免责声明

本项目仅提供播放器框架与扩展运行机制，不内置、不分发任何影视内容源。扩展由用户自行选择安装，其内容与可用性由对应第三方站点负责。

## 许可证

本项目基于 [GNU General Public License v3.0](LICENSE) 开源，Copyright (C) 2026 HW。你可以自由使用、修改和分发本项目，但基于本项目的修改版本同样必须以 GPL-3.0 开源并提供源代码。

内嵌的第三方组件许可（如 MIT 协议的 `grain_engine`）见 App 内「我的 → 关于 → 开源许可」。
