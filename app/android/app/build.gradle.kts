plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 持久 Release 签名参数从环境变量（CI Secrets 注入）或 Gradle 属性读取，绝不入库。
fun signingParam(name: String): String? =
    (System.getenv(name) ?: (project.findProperty(name) as? String))?.takeIf { it.isNotBlank() }

val releaseKeystorePath = signingParam("TIERPULSE_KEYSTORE_FILE")
val releaseStorePassword = signingParam("TIERPULSE_KEYSTORE_PASSWORD")
val releaseKeyAlias = signingParam("TIERPULSE_KEY_ALIAS")
val releaseKeyPassword = signingParam("TIERPULSE_KEY_PASSWORD")
val hasReleaseKeystore = releaseKeystorePath != null && file(releaseKeystorePath).exists() &&
    releaseStorePassword != null && releaseKeyAlias != null && releaseKeyPassword != null

// CI 标记强制签名时拒绝任何 debug 回退，确保发布包不会换成临时签名导致无法覆盖升级。
if (signingParam("TIERPULSE_REQUIRE_RELEASE_SIGNING") == "true" && !hasReleaseKeystore) {
    throw GradleException("TIERPULSE_REQUIRE_RELEASE_SIGNING=true，但 Release 密钥库文件不存在或密码/别名不完整，拒绝回退 debug 签名")
}

android {
    namespace = "com.tierpulse.tierpulse"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "27.3.13750724"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.tierpulse.tierpulse"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk {
            abiFilters += listOf("arm64-v8a")
        }
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
            // 本应用的原生库（EasyTier 内核与 Rust 控制面）仅提供 arm64-v8a；
            // 排除 Flutter 默认附带的其它 ABI 库，避免 32 位 / x86_64 设备安装后在加载内核时崩溃。
            excludes += listOf(
                "lib/armeabi-v7a/**",
                "lib/x86/**",
                "lib/x86_64/**",
                "lib/riscv64/**",
            )
        }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("tierpulseRelease") {
                storeFile = file(releaseKeystorePath!!)
                storePassword = releaseStorePassword!!
                keyAlias = releaseKeyAlias!!
                keyPassword = releaseKeyPassword!!
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("tierpulseRelease")
            } else {
                logger.warn("WARNING: 未配置持久 Release 签名参数，回退 debug 签名（跨 CI 构建不可覆盖升级）")
                signingConfigs.getByName("debug")
            }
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

flutter {
    source = "../.."
}
