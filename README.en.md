<p align="center">
  <img src="https://github.com/HW-public/grain_video/raw/main/assets/brand/icon_legacy.png" width="120" alt="Grain Video Logo" />
</p>

<h1 align="center">Grain Video (grain_video)</h1>

<p align="center">Cross-platform anime / video aggregation player built with Flutter and a WASM plugin sandbox.</p>

<p align="center">
  <a href="README.md">简体中文</a> | <strong>English</strong>
</p>

<p align="center">
  <a href="https://github.com/HW-public/grain_video/releases/latest"><img src="https://img.shields.io/github/v/release/HW-public/grain_video?display_name=tag&sort=semver" alt="Release" /></a>
  <a href="https://github.com/HW-public/grain_video/actions/workflows/dart.yaml"><img src="https://github.com/HW-public/grain_video/actions/workflows/dart.yaml/badge.svg" alt="CI" /></a>
  <img src="https://img.shields.io/badge/platform-Android%20%7C%20Windows-3ddc84" alt="Platform" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-blue.svg" alt="License: GPL-3.0" /></a>
</p>

## Overview

Grain Video abstracts content sources into pluggable WASM extensions: the app handles aggregation, search, playback and download management, while extensions parse individual sites. Extensions run in a WebAssembly sandbox isolated from the host and can only call capabilities the host explicitly exposes, such as HTTP, XPath and cryptography.

Supports **Android** and **Windows** desktop, adapted for phones, tablets and wide windows.

## Screenshots

<p align="center">
  <img src="https://github.com/HW-public/grain_video/raw/main/docs/screenshots/home.png" width="240" alt="Home feed" />
  <img src="https://github.com/HW-public/grain_video/raw/main/docs/screenshots/search.png" width="240" alt="Cross-extension search" />
  <img src="https://github.com/HW-public/grain_video/raw/main/docs/screenshots/player.png" width="240" alt="Player page" />
</p>
<p align="center">
  <img src="https://github.com/HW-public/grain_video/raw/main/docs/screenshots/extensions.png" width="240" alt="Extension management" />
  <img src="https://github.com/HW-public/grain_video/raw/main/docs/screenshots/repository.png" width="240" alt="Extension repository" />
  <img src="https://github.com/HW-public/grain_video/raw/main/docs/screenshots/me.png" width="240" alt="Me" />
</p>

> Captured on a real Android device running v1.0.3; all images are actual app screens.

## Getting Started

### Download & Install

Download the latest release from [Releases](https://github.com/HW-public/grain_video/releases/latest):

| APK suffix | Device |
| --- | --- |
| `android-arm64-v8a.apk` | Most recent Android phones and tablets (recommended) |
| `android-armeabi-v7a.apk` | Legacy 32-bit ARM devices (extensions run on the engine's built-in Pulley interpreter) |
| `android-x86_64.apk` | x86 Android emulators or devices |
| `android-universal.apk` | Pick this if unsure about the device ABI; includes all ABIs |

On Windows, build and run from source (see "Developer Guide" below).

### Install Extensions

The app ships with no content sources. Open **Me → Extensions → Install Extension** to install extensions from [grain_plugins](https://github.com/HW-public/grain_plugins) or a local `.wasm` file. Repository installs are verified with an Ed25519 signature and SHA-256 before installation.

## Features

- **Multi-source aggregation & search**: browse recent updates by extension, search across extensions, and get follow-up update alerts
- **WASM plugin sandbox**: extensions are distributed as WebAssembly binaries with linear-memory isolation, execution-time interruption and a memory cap, so a faulty extension cannot take down the host
- **Complete playback experience**: episode picker, playback speed, resume, aspect ratio, screen lock, brightness/volume gestures and immersive landscape controls
- **Offline downloads**: HLS (including AES-128) and direct links, resumable downloads, pause/resume and preview of partial downloads
- **Personalization**: multiple theme colors, light/dark mode, font-size adjustment and a global network proxy
- **In-app self-update**: automatically picks the APK matching the device ABI, with normal and forced-update prompts

## Tech Stack & Architecture

Flutter 3.50.1 / Dart ^3.8.0 · Riverpod · Drift (SQLite) · media_kit · dio · go_router · flutter_i18n

```text
lib/
├── main.dart / app.dart     # Entry point, preloading and MaterialApp.router
├── app_shell.dart           # Top-level shell (bottom nav / wide-screen rail, update checks)
├── core/                    # Business-free foundation (theme, errors, updates, shared widgets)
├── data/                    # Drift database and repositories
├── extension/               # Application-side wrapper for grain_engine (load, call, logs)
└── features/<x>/            # home / search / player / downloads / extensions / me / onboarding
```

Layering is enforced by `tool/check_imports.dart`: `core ← data / extension ← features`, and features may not import each other. Related repositories:

- [grain_engine](https://github.com/HW-public/grain_engine): WASM runtime and Flutter bindings (wasmtime 51)
- [grain_plugins](https://github.com/HW-public/grain_plugins): extension templates, repository and version distribution

More design details are in the `docs/` directory (Chinese):

| Document | Contents |
| --- | --- |
| [Architecture](docs/architecture.md) | Module layering, dependency matrix, naming and testing conventions, rules |
| [Playback network & buffering](docs/player-playback-pipeline.md) | mpv buffering tuning, CDN node selection, HLS discontinuity filtering, seek and troubleshooting |
| [Extension network contract](docs/plugin-network-contract.md) | `watch` return value `network` field (`resolve` + `hosts`) spec |
| [Plugin update mechanism](docs/plugin-update.md) | Safe replacement, online update service, signature verification and distribution manifest |
| [Interaction & motion](docs/interaction-motion.md) | Motion tokens, component strategy, scene choreography and fallback gating |

## FAQ & Feedback

- **Help Center**: in-app under **Me → About → Help Center**, with keyword search, category filters and FAQ answers
- **Feedback**: in-app under **Me → About → Feedback**, or open an [Issue](https://github.com/HW-public/grain_video/issues) (include device model, OS version and relevant logs)

## Developer Guide

### Prerequisites

- Flutter **3.50.1** (Dart ^3.8.0)
- Android: JDK 17, Android SDK (compileSdk 36 / NDK 28)
- Windows: Visual Studio 2022 desktop development workload

```bash
# 1. Fetch the engine artifacts into .deps/ (version in .engine-version)
bash tool/fetch_engine.sh
flutter pub get

# 2. Run
flutter run -d windows
flutter run -d <device-id>

# 3. Pre-commit checks
dart format --output=none --set-exit-if-changed lib test
flutter analyze lib test
dart run tool/check_imports.dart
flutter test
```

### Build & Release

```bash
flutter build apk --release --split-per-abi
```

Pushing a `v*` tag triggers `.github/workflows/release.yml`, which builds signed split APKs plus a universal APK and creates a GitHub Release. The release body comes from `release-notes/<tag>.md`; a leading `[force]` line marks a forced update. The signing files `android/key.properties` and the keystore are not committed.

## Disclaimer

This project only provides the player framework and extension runtime. It does not bundle or distribute any video content sources. Extensions are installed at the user's discretion, and their content and availability are the responsibility of the corresponding third-party sites.

## License

This project is licensed under the [GNU General Public License v3.0](LICENSE), Copyright (C) 2026 HW. You may use, modify and distribute it freely, but modified versions based on this project must also be released under GPL-3.0 with source code provided.

Licenses of bundled third-party components (such as the MIT-licensed `grain_engine`) are listed in-app under **Me → About → Open Source Licenses**.
