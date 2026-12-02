import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 签名口令从 android/key.properties 读取，不写进构建脚本。
// 该文件含明文口令：禁止外发、禁止提交版本库。
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    namespace = "com.example.woaikan"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = file(keystoreProperties["storeFile"] as String)
            storePassword = keystoreProperties["storePassword"] as String
            // 必须显式声明 PKCS12。后缀是 .keystore 时工具会推断成 JKS，
            // 报 Invalid keystore format 且不说明原因。
            storeType = "PKCS12"
        }
    }

    defaultConfig {
        applicationId = "com.example.woaikan"
        // minSdk 固定 29（Android 10），不随 Flutter 模板浮动。
        // 上浮会在升级 Flutter 时静默收窄机型覆盖。
        minSdk = 29
        targetSdk = flutter.targetSdkVersion
        // versionCode 由 pubspec 的 +N 决定；--split-per-abi 时 Flutter 会再加
        // 1000 × ABI 编号（arm64-v8a = 2），即 +1 实际安装包是 2001。
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        // debug 也用正式证书：与 release 签名一致，装机时可直接覆盖安装，
        // 不需要先卸载（卸载会清掉登录态与本地缓存）。
        debug {
            signingConfig = signingConfigs.getByName("release")
        }
        release {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // QQ 互联 SDK。官方不发布到 Maven，只能引本地 jar。
    // 原件在 硬需文件/QQ互联/，此处必须是工程内这一份——构建只认 libs 下的，
    // 换版本时两处同步，否则会出现「构建用的还是旧版」而无人察觉。
    implementation(files("libs/open_sdk_lite.jar"))
    // 应用内更新要用 FileProvider 把 files/update/ 下的 APK 授权给系统安装器。
    // 显式声明而不是依赖 Flutter embedding 的传递依赖，避免升级 Flutter 后
    // 传递版本变化导致编译期忽然找不到类。
    implementation("androidx.core:core-ktx:1.13.1")
}

flutter {
    source = "../.."
}
