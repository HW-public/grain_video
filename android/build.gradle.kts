allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

// AGP 内置 Lint 的 CommentDetector 在新版 AGP 上崩溃
// （NoSuchMethodError: java.util.List.removeLast()），导致所有含 Java 源码的
// 插件（url_launcher_android 等）的 lintVitalRelease 直接终止构建。
// 这是 Lint 自身缺陷，与本项目代码无关；禁用这两条注释类检查即可绕过，
// 其余 lint 规则照常执行。
subprojects {
    plugins.withId("com.android.library") {
        extensions.configure<com.android.build.api.dsl.LibraryExtension>("android") {
            lint {
                disable += setOf("EasterEgg", "StopShip")
            }
        }
    }
    plugins.withId("com.android.application") {
        extensions.configure<com.android.build.api.dsl.ApplicationExtension>("android") {
            lint {
                disable += setOf("EasterEgg", "StopShip")
            }
        }
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
