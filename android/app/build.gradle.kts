import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "top.wprop.grain_video"
    // media_kit 1.2.6 系要求 compileSdk 36 / NDK 27（本机均已安装）
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        // flutter_local_notifications 要求核心库脱糖（java.time 等 API 下探到低版本 Android）。
        isCoreLibraryDesugaringEnabled = true
    }

    kotlin {
        compilerOptions {
            jvmTarget.set(JvmTarget.JVM_11)
        }
    }

    defaultConfig {
        applicationId = "top.wprop.grain_video"
        // minSdk 21；targetSdk 36：Android 15+ 对 target>=35 强制边到边；
        // target<35 在 Android 17 真机会保留旧布局（状态栏不覆盖内容、
        // insets 为 0，播放页黑条失效）。Google Play 2026-08 起新包也要求 36。
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // grain_engine v1.1.0 起不再提供 armeabi-v7a 原生库
        // （wasmi 后端已决策不做，构建脚本对该 ABI 退出码 2）。
        // 不打进 APK 可避免 32 位设备装上后 libgrain_wasm_dart.so
        // 缺失导致插件全部装载失败。
        // --split-per-abi 由 Flutter 插件自行管理 ABI，此时设置 ndk.abiFilters
        // 会与 AGP splits 冲突，故仅在非分包构建时显式声明。
        if (project.findProperty("split-per-abi")?.toString()?.toBoolean() != true) {
            ndk {
                abiFilters += listOf("arm64-v8a", "x86_64")
            }
        }
    }

    // 签名方案：读 android/key.properties（不进版本库）；文件不存在时 release 回落 debug 签名
    val keyProperties = Properties().apply {
        val f = rootProject.file("key.properties")
        if (f.exists()) f.inputStream().use { load(it) }
    }
    signingConfigs {
        create("release") {
            if (keyProperties.getProperty("storeFile") != null) {
                storeFile = file(keyProperties.getProperty("storeFile")!!)
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
                enableV1Signing = true
                enableV2Signing = true
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keyProperties.getProperty("storeFile") != null) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    // release APK 直接输出正式命名：grainVideo-{版本号}-android-{架构|universal}.apk
    applicationVariants.all {
        val variant = this
        if (variant.buildType.name == "release") {
            variant.outputs.forEach { output ->
                val apkOutput = output as com.android.build.gradle.api.ApkVariantOutput
                val stem = apkOutput.outputFileName.removeSuffix(".apk")
                val abi = stem.removePrefix("app-").removeSuffix("-release")
                val target = if (abi != stem && abi != "release") abi else "universal"
                apkOutput.outputFileName = "grainVideo-${variant.versionName}-android-$target.apk"
            }
        }
    }

    // Android 15+ 16KB 页大小合规：原生库以未压缩 + 16KB 页对齐方式打包。
    // 同时排除不受支持的 32 位 ARM 原生库：grain_engine v1.1.0 起不再提供
    // armeabi-v7a（wasmi 后端已决策不做），Flutter Gradle 插件会在
    // defaultConfig 之后重设 abiFilters，因此只能在这里按路径排除。
    packagingOptions {
        jniLibs {
            useLegacyPackaging = false
            excludes += setOf("lib/armeabi-v7a/**", "lib/armeabi/**")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

// Flutter 的 copyFlutterApksRelease 会按固定规则把 APK 复制为 app-<abi>-release.apk，
// 构建完成后在 flutter-apk/ 下同步生成正式命名的副本，省去手动改名。
tasks.configureEach {
    if (name == "assembleRelease") {
        doLast {
            val dir = layout.buildDirectory.dir("outputs/flutter-apk").get().asFile
            val version = flutter.versionName
            dir.listFiles()?.forEach { file ->
                val match = Regex("app(?:-([a-z0-9_-]+))?-release\\.apk").matchEntire(file.name)
                if (match != null) {
                    val abi = match.groupValues[1].ifEmpty { "universal" }
                    file.copyTo(File(dir, "grainVideo-$version-android-$abi.apk"), overwrite = true)
                }
            }
        }
    }
}
