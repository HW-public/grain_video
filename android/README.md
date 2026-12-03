# Android 构建说明

## grain_wasm 原生库（libgrain_wasm_dart.so）

grain_video 的扩展系统基于 WASM 插件（grain_plugins），运行时依赖
grain_engine 内的 WASM 运行时执行插件。

原生库**不属于本 App 的 jniLibs**：grain_engine 是一个 Flutter 插件，
Android 模块在 `grain_engine/android/src/main/jniLibs/<abi>/`，
App 依赖 grain_engine 后由 Flutter 工具链自动合并进 APK。

Android 上的加载顺序（grain_engine 内 `lib/src/grain_wasm/src/ffi/io.dart`）：

1. 环境变量 `GRAIN_WASM_DART_DYNAMIC_LIBRARY` 指定的路径
2. 裸库名 `libgrain_wasm_dart.so` —— Android 从 APK 的 `lib/<abi>/` 加载
3. `.dart_tool` / localTesting 路径

### 来源与更新

原生库随 **grain_engine 的 Release 产物**分发（产物内含插件模块与
`jniLibs`）。App 侧的常规更新流程：

```bash
# 修改 .engine-version 为目标版本后
bash tool/fetch_engine.sh   # 下载引擎 Release 到 .deps/
flutter pub get
```

只有需要**修改引擎原生库**时，才在 grain_engine 源码仓库操作：

```bash
cd native/runtime
ANDROID_NDK_HOME=D:/Android/Sdk/ndk/29.0.13113456 ./build_android.sh jniLibs
cp -r jniLibs/* ../android/src/main/jniLibs/   # 16KB 对齐产物
# 然后发布新版本：tool/package_release.sh → GitHub Release
```

要求：Rust（`aarch64-linux-android` / `armv7-linux-androideabi` /
`x86_64-linux-android` target）、`cargo-ndk`、NDK r28+。

脚本行为：arm64-v8a / x86_64 用 wasmtime 后端；armeabi-v7a 用 wasmi 后端
（wasmtime 不支持 armv7），并同步切换 `src/api.rs`。

### 产物

```
grain_engine/android/src/main/jniLibs/arm64-v8a/libgrain_wasm_dart.so
grain_engine/android/src/main/jniLibs/armeabi-v7a/libgrain_wasm_dart.so
grain_engine/android/src/main/jniLibs/x86_64/libgrain_wasm_dart.so
```

App 侧不需要任何 jniLibs 目录。

### 校验

```bash
# ELF 对齐（源文件在 grain_engine）
readelf -lW grain_engine/android/src/main/jniLibs/arm64-v8a/libgrain_wasm_dart.so | grep LOAD
# align 应为 0x4000

# 确认打进 APK
unzip -l build/app/outputs/flutter-apk/app-debug.apk | grep libgrain_wasm_dart
```

### 缓存注意

替换插件 jniLibs 的 `.so` 后直接构建，APK 可能仍是旧库（Gradle
`stripped_native_libs` 中间产物不失效）。删
`build/app/intermediates/{merged_native_libs,merged_jni_libs,stripped_native_libs}`
或 `flutter clean` 后重建。

### 与 Windows 的关系

Windows 桌面端用 grain_engine 内嵌的 `native/windows-x64/grain_wasm_dart.dll`
（由 `native_bootstrap.dart` 拷到 `.dart_tool/grain_wasm/` 后加载）；
两条链路共用同一份运行时源码。
